-- Rules the database keeps by itself, whichever screen, script or sync makes the change.
--
-- The app says who is acting, once per transaction:
--   SET LOCAL app.workspace_id = '1';
--   SET LOCAL app.user_id = '7';
--
-- The database believes what the app says here. It can't check who is really logged in.
--
-- Two functions below are SECURITY DEFINER: they run with the rights of the role that
-- loaded this file, so they can write to tables the app's own role can't touch. That is
-- why they have a fixed search_path, and why nobody else may attach them to a table.

CREATE FUNCTION app_user_id() RETURNS bigint LANGUAGE sql STABLE AS
$$ SELECT nullif(current_setting('app.user_id', true), '')::bigint $$;

-- ---------------------------------------------------------------- updated_at

CREATE FUNCTION set_updated_at() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.updated_at := clock_timestamp();
  RETURN NEW;
END $$;

CREATE TRIGGER companies_updated BEFORE UPDATE ON companies FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER people_updated    BEFORE UPDATE ON people    FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER deals_updated     BEFORE UPDATE ON deals     FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER notes_updated     BEFORE UPDATE ON notes     FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- -------------------------------------------------------------- closing deals

-- Closing a deal stamps the time, and reopening clears it. Only lost deals keep a lost
-- reason. Leave closed_at empty to use the database's clock.
--
-- now() is the time the transaction began, so it can be a moment before a move made in
-- that same transaction. Then the deal closes at the time of the move. Any other closing
-- date before the deal entered its last stage is refused.
CREATE FUNCTION set_deal_closed_at() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  last_entered timestamptz := NEW.created_at;
BEGIN
  IF NEW.status <> 'lost' THEN
    NEW.lost_reason_id := NULL;
  END IF;
  IF NEW.status = 'open' THEN
    NEW.closed_at := NULL;
  ELSIF NEW.closed_at IS NULL THEN
    NEW.closed_at := clock_timestamp();
  ELSIF NEW.closed_at > clock_timestamp() THEN
    RAISE EXCEPTION 'closed_at is in the future. Use expected_close_on for a date you hope for';
  END IF;

  IF TG_OP = 'UPDATE' THEN
    SELECT max(entered_at) INTO last_entered FROM deal_stage_history
     WHERE workspace_id = NEW.workspace_id AND deal_id = NEW.id;
  END IF;
  IF NEW.status <> 'open' AND last_entered > clock_timestamp() THEN
    RAISE EXCEPTION 'the deal entered its last stage in the future, on %. Check created_at', last_entered;
  END IF;
  IF NEW.closed_at < last_entered THEN
    IF NEW.closed_at < now() THEN
      RAISE EXCEPTION 'closed_at is before the deal entered its last stage, on %', last_entered;
    END IF;
    NEW.closed_at := last_entered;
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER deals_closed_at BEFORE INSERT OR UPDATE OF status, closed_at ON deals
  FOR EACH ROW EXECUTE FUNCTION set_deal_closed_at();

-- -------------------------------------------------------------- stage history

-- A new deal opens its first row. A move closes one row and opens the next.
-- Winning or losing closes the last row. Reopening starts a new one. Moving and
-- closing in one step counts as no time at all in the last stage.
--
-- Importing old deals: this creates one row per deal, from created_at to closed_at.
-- If the old system has real stage dates, replace those rows with them. The app's own
-- role can't do that, so run the import as the trusted role (see schema/README.md).
CREATE FUNCTION track_deal_stage() RETURNS trigger LANGUAGE plpgsql
  SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE
  moment timestamptz := coalesce(NEW.closed_at, clock_timestamp());  -- a closed deal ends when it closed
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO deal_stage_history (workspace_id, deal_id, stage_id, entered_at, left_at, moved_by)
    VALUES (NEW.workspace_id, NEW.id, NEW.stage_id, NEW.created_at, NEW.closed_at, app_user_id());
    RETURN NULL;
  END IF;

  IF OLD.status <> 'open' AND NEW.status <> 'open' THEN
    IF NEW.stage_id <> OLD.stage_id THEN
      RAISE EXCEPTION 'Reopen deal % before moving it to another stage', NEW.id;
    END IF;
    -- someone corrected the closing date, so correct the last row too
    UPDATE deal_stage_history SET left_at = NEW.closed_at
     WHERE id = (SELECT id FROM deal_stage_history WHERE deal_id = NEW.id ORDER BY entered_at DESC, id DESC LIMIT 1);
    RETURN NULL;
  END IF;
  IF NEW.stage_id = OLD.stage_id AND NEW.status = OLD.status THEN
    RETURN NULL;
  END IF;

  IF OLD.status = 'open' THEN
    UPDATE deal_stage_history SET left_at = moment WHERE deal_id = NEW.id AND left_at IS NULL;
  END IF;

  IF NEW.status = 'open' OR NEW.stage_id <> OLD.stage_id THEN
    INSERT INTO deal_stage_history (workspace_id, deal_id, stage_id, entered_at, left_at, moved_by)
    VALUES (NEW.workspace_id, NEW.id, NEW.stage_id, moment, NEW.closed_at, app_user_id());
  END IF;
  RETURN NULL;
END $$;

REVOKE EXECUTE ON FUNCTION track_deal_stage() FROM PUBLIC;

CREATE TRIGGER deals_stage_history AFTER INSERT OR UPDATE OF stage_id, status, closed_at ON deals
  FOR EACH ROW EXECUTE FUNCTION track_deal_stage();

-- -------------------------------------------------------------- custom fields

-- Reject keys that aren't defined and values of the wrong type. Without this,
-- you end up with "Industry", "industry" and "Indutsry" on different records.
-- Archived fields keep their old values but stay on the list of known keys.
CREATE FUNCTION check_custom_fields() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  field record;
  def   custom_field_definitions;
  kind  text;
BEGIN
  IF TG_OP = 'UPDATE' AND NEW.custom_fields = OLD.custom_fields THEN
    RETURN NEW;
  END IF;
  FOR field IN SELECT key, value FROM jsonb_each(NEW.custom_fields) LOOP
    SELECT * INTO def FROM custom_field_definitions
     WHERE workspace_id = NEW.workspace_id AND entity = TG_TABLE_NAME AND key = field.key;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Unknown custom field "%" on %', field.key, TG_TABLE_NAME;
    END IF;
    kind := jsonb_typeof(field.value);
    IF kind = 'null' THEN
      CONTINUE;
    END IF;
    IF kind <> (CASE def.field_type WHEN 'number' THEN 'number' WHEN 'boolean' THEN 'boolean' ELSE 'string' END) THEN
      RAISE EXCEPTION 'Custom field "%" must be a %', field.key, def.field_type;
    END IF;
    IF def.field_type = 'choice' AND NOT (field.value #>> '{}') = ANY (def.choices) THEN
      RAISE EXCEPTION '"%" is not a choice for custom field "%"', field.value #>> '{}', field.key;
    END IF;
    IF def.field_type = 'date' THEN
      IF (field.value #>> '{}') !~ '^\d{4}-\d{2}-\d{2}$' THEN
        RAISE EXCEPTION 'Custom field "%" must look like 2026-03-31', field.key;
      END IF;
      PERFORM (field.value #>> '{}')::date;  -- fails on dates that don't exist
    END IF;
  END LOOP;
  RETURN NEW;
END $$;

CREATE TRIGGER companies_custom_fields BEFORE INSERT OR UPDATE OF custom_fields ON companies FOR EACH ROW EXECUTE FUNCTION check_custom_fields();
CREATE TRIGGER people_custom_fields    BEFORE INSERT OR UPDATE OF custom_fields ON people    FOR EACH ROW EXECUTE FUNCTION check_custom_fields();
CREATE TRIGGER deals_custom_fields     BEFORE INSERT OR UPDATE OF custom_fields ON deals     FOR EACH ROW EXECUTE FUNCTION check_custom_fields();

-- ------------------------------------------------------------------ audit log

-- To cover another table, give it an id and a workspace_id, and add a trigger below.
CREATE FUNCTION write_audit_log() RETURNS trigger LANGUAGE plpgsql
  SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE
  old_row jsonb := CASE WHEN TG_OP = 'INSERT' THEN '{}' ELSE to_jsonb(OLD) END;
  new_row jsonb := CASE WHEN TG_OP = 'DELETE' THEN '{}' ELSE to_jsonb(NEW) END;
  this    jsonb := CASE WHEN TG_OP = 'DELETE' THEN old_row ELSE new_row END;
  was     jsonb;
  became  jsonb;
BEGIN
  SELECT jsonb_object_agg(key, old_row -> key) FILTER (WHERE old_row ? key),
         jsonb_object_agg(key, new_row -> key) FILTER (WHERE new_row ? key)
    INTO was, became
    FROM jsonb_object_keys(old_row || new_row) AS key
   WHERE key <> 'updated_at' AND (old_row -> key) IS DISTINCT FROM (new_row -> key);

  IF was IS NULL AND became IS NULL THEN
    RETURN NULL;  -- nothing really changed
  END IF;
  INSERT INTO audit_log (workspace_id, user_id, table_name, record_id, action, before, after)
  VALUES ((this ->> 'workspace_id')::bigint, app_user_id(), TG_TABLE_NAME, (this ->> 'id')::bigint, lower(TG_OP), was, became);
  RETURN NULL;
END $$;

REVOKE EXECUTE ON FUNCTION write_audit_log() FROM PUBLIC;

CREATE TRIGGER companies_audit AFTER INSERT OR UPDATE OR DELETE ON companies FOR EACH ROW EXECUTE FUNCTION write_audit_log();
CREATE TRIGGER people_audit    AFTER INSERT OR UPDATE OR DELETE ON people    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
CREATE TRIGGER deals_audit     AFTER INSERT OR UPDATE OR DELETE ON deals     FOR EACH ROW EXECUTE FUNCTION write_audit_log();
CREATE TRIGGER person_emails_audit    AFTER INSERT OR UPDATE OR DELETE ON person_emails    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
CREATE TRIGGER person_phones_audit    AFTER INSERT OR UPDATE OR DELETE ON person_phones    FOR EACH ROW EXECUTE FUNCTION write_audit_log();
CREATE TRIGGER roles_audit            AFTER INSERT OR UPDATE OR DELETE ON roles            FOR EACH ROW EXECUTE FUNCTION write_audit_log();
CREATE TRIGGER role_permissions_audit AFTER INSERT OR UPDATE OR DELETE ON role_permissions FOR EACH ROW EXECUTE FUNCTION write_audit_log();
CREATE TRIGGER memberships_audit      AFTER INSERT OR UPDATE OR DELETE ON memberships      FOR EACH ROW EXECUTE FUNCTION write_audit_log();

-- This stops everyday mistakes by any role. It can't stop the table's owner, who can
-- still TRUNCATE the log or switch the trigger off. Never let the app log in as the owner.
CREATE FUNCTION refuse_change() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'The audit log can only be added to';
END $$;

CREATE TRIGGER audit_log_is_append_only BEFORE UPDATE OR DELETE ON audit_log
  FOR EACH ROW EXECUTE FUNCTION refuse_change();

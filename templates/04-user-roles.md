# Who can see and do what

Agree on this before you build. Adding it later means checking every screen again.

**Own** = only records assigned to them. **Team** = their team's records. **All** = everything. **No** = not at all.

The entries below are a starting point. Change them to fit your business.

| | Salesperson | Team lead | Operations | Finance | Admin | Outside partner |
|---|---|---|---|---|---|---|
| See companies and people | All | All | All | All | All | Own |
| Edit companies and people | Own | Team | All | No | All | No |
| See deals | Own | Team | All | All | All | Own |
| Edit deals and move stages | Own | Team | All | No | All | No |
| See deal amounts | Own | Team | All | All | All | No |
| Reopen a closed deal | No | Team | No | No | All | No |
| Reassign owners | No | Team | All | No | All | No |
| See call and email text | Own | Team | No | No | All | No |
| Merge duplicates | No | Team | All | No | All | No |
| Delete and restore | No | No | No | No | All | No |
| Import | No | No | All | No | All | No |
| **Export** | No | Team | No | All | All | No |
| Change stages and fields | No | No | All | No | All | No |
| Add users and roles | No | No | No | No | All | No |
| See the audit log | No | No | No | No | All | No |

In the [example schema](../schema/01_tables.sql), each "Own", "Team" or "All" is one row in `role_permissions`. The app has to check it. Finer rules, such as hiding amounts or merging, need more `resource` or `action` values than the schema starts with.

## Questions that catch people out

- What can a salesperson see when a colleague already works with the same company?
- What happens to someone's deals on the day they leave? Who does it, and how fast is their login closed?
- Can a manager read private notes?
- Who may export the whole customer list? Keep it to as few people as you can, and log it.
- Do outside partners need a login, or would a report do?
- Who has a second admin login if the first admin is away?

<a href="https://slashdev.io/playbooks/custom-crm-vs-salesforce-3-year-tco"><img src="assets/banner.jpg" alt="Custom CRM: build or buy? How to decide, what to build first, and a data model you can start from. Decision guide, PostgreSQL schema, working example and templates. By Slashdev" width="100%"></a>

# Custom CRM: should you build one or buy one?

**Most small teams should buy a CRM. Build a custom one when the way you work is the reason customers choose you, and you've already tried to make a ready-made CRM fit.** In between, you can often extend the CRM you have, or connect it to your other systems, for far less work.

This guide helps you decide, and then start: what a CRM needs, what to leave out of the first version, a [database schema](schema/) to build on, a [working example](#try-it-the-example) and [templates](#templates) to copy.

**Last checked: December 19, 2026.**

**On this page:** [Build or buy](#build-extend-connect-or-buy) · [What a CRM needs](#what-every-crm-needs) · [First version](#what-goes-in-the-first-version) · [Plan](#the-plan-phase-by-phase) · [Data model](#the-data-model) · [Choices people regret](#nine-choices-people-regret-later) · [Run the example](#try-it-the-example) · [Owning your data](#who-owns-the-data-and-how-do-you-leave) · [Mistakes](#common-mistakes) · [Templates](#templates) · [Questions](#common-questions)

---

## Build, extend, connect or buy?

<img src="assets/four-choices.jpg" alt="Four ways to get the CRM you need. Buy if you sell the way most teams do. Extend if a product mostly fits. Connect if the trouble is copying data between systems. Build if how you work is the reason you win and no product fits it" width="100%">

| What's true for you | Best choice | Why |
|---|---|---|
| You're a small team, and your deals go from lead to quote to signed | **Buy** | Ready-made CRMs are built for this. You can start right away |
| You have no CRM yet, or only a spreadsheet | **Buy** | Use one for a while first. You'll learn what you really need |
| The CRM fits, but people ignore it | **Fix how you use it** | A new system won't cure this. Remove fields, agree on stages, and have managers use it too |
| It mostly fits, but one step doesn't | **Extend** | Add custom fields, automations or one custom screen |
| People copy data between the CRM and other systems | **Connect** | The CRM isn't the problem. The gap between systems is |
| You pay for many logins, but most people only need one screen | **Extend** | Give them a simple portal on top, if your CRM's terms allow it |
| Your business runs on something a CRM doesn't have, such as properties, routes or claims | **Extend or build** | Check whether custom objects can handle it first |
| Your team works around the CRM every day, and you've tried to fix it | **Build** | You're already running your own system, in spreadsheets |
| The CRM is part of what you sell, such as a portal for franchisees or partners | **Build** | You need control over how it works and who can log in |

### Check yourself before you build

Say yes to all five, or don't build yet:

1. Can you name three things your current CRM can't do, with a real example of each?
2. Have you asked the vendor, or someone who knows the product well, whether it can?
3. Is there one person on your side who will own this, and has time for it?
4. Will you still want it in three years?
5. Can you pay for upkeep, not only for the build?

**What you take on when you build:** hosting, backups, security updates, fixing bugs, and every new feature. With a ready-made CRM, the vendor does most of that. This is the cost people forget.

---

## What every CRM needs

| Part | What it does | You know it works when |
|---|---|---|
| **Companies and people** | Who you sell to, and who works where | You can find anyone in seconds, once |
| **Deals** | What you might sell, for how much, and who owns it | Nobody keeps a private list |
| **Pipelines and stages** | The steps a deal goes through | Two salespeople put the same deal in the same stage |
| **Timeline** | Every call, email, meeting and note in one place | You can take over a colleague's deal without asking them |
| **Tasks** | What happens next, who does it, and when | Every open deal has a next step |
| **Reports** | The few questions you ask every week | You stopped building them by hand |
| **Roles** | Who can see, change and export what | Someone who leaves can't take the customer list |
| **Import and export** | Getting data in and out | You can download everything yourself, today |
| **History** | Who changed what, and when | "Who moved this deal?" has an answer |

## What goes in the first version

The first version should do one job: replace what you use today, for one team, without losing anything.

| In the first version | Leave for later | Why it can wait |
|---|---|---|
| Companies, people and deals | Products, quotes and contracts | Link to the tool you use now |
| One pipeline, with real stages | More pipelines | The second is easy once the first works |
| Notes and tasks | Two-way email and calendar sync | It's useful, and harder than it looks. Start by logging emails one way |
| Import from your old system | Cleaning up every old record | Move what you need and keep the rest in an archive |
| Search and filters | A report builder | Build your five real reports instead |
| Login, roles and an audit log | Detailed rules for every field | Three or four roles cover most teams |
| Export to CSV | A public API | Add it when a second system needs it |
| Works in a phone browser | A mobile app | First see who uses it on the road |
| **Stage history, from day one** | AI lead scoring and forecasts | They need history you don't have yet |

**Stage history is the one thing you can't add later.** You can start recording it any day, but you can't go back and fill in the past.

---

## The plan, phase by phase

There are no dates or prices here, because they depend on your data and your connections. Move on when the "done when" is true, not when a date arrives.

| Phase | What happens | Done when |
|---|---|---|
| **1. Decide** | Fill in the [requirements worksheet](templates/01-requirements-worksheet.md). Try to buy or extend first | You can say in one sentence why you're building |
| **2. Design** | Agree on stages, roles and the five reports. Click through simple mock-ups | The people who'll use it have said "yes, that's how we work" |
| **3. Build the core** | Companies, people, deals, timeline, tasks, login and roles | One salesperson can run one real deal in it, start to finish |
| **4. Move the data** | [List your fields](templates/02-field-inventory.md), [clean them](templates/03-data-cleaning-checklist.md), and import into a test copy more than once | The totals match the old system, and you can explain every difference |
| **5. Use it with one team** | A few people use only the new CRM. Fix what slows them down | They don't open the old one anymore |
| **6. Switch everyone** | Make the old system read-only, import the last changes, and train people on their own deals | Nobody needs the old system for daily work |
| **7. Improve** | Add connections and automations one at a time | Each one solves a problem somebody named |

**The part people underestimate is phase 4.** Start the field list in phase 1. What you find there changes the design.

---

## The data model

This is the core of the [PostgreSQL schema](schema/). It's a general starting point, not a copy of any product.

```mermaid
erDiagram
    COMPANIES ||--o{ COMPANY_PEOPLE : "employs"
    PEOPLE ||--o{ COMPANY_PEOPLE : "works at"
    COMPANIES |o--o{ DEALS : "buys through"
    DEALS ||--o{ DEAL_PEOPLE : "involves"
    PEOPLE ||--o{ DEAL_PEOPLE : "joins"
    PIPELINES ||--o{ STAGES : "is made of"
    STAGES ||--o{ DEALS : "holds now"
    DEALS ||--o{ DEAL_STAGE_HISTORY : "moved through"
    STAGES ||--o{ DEAL_STAGE_HISTORY : "was visited in"
    DEALS |o--o{ TASKS : "needs"
    ACTIVITIES ||--o{ ACTIVITY_LINKS : "is linked by"
    DEALS |o--o{ ACTIVITY_LINKS : "timeline"
    PEOPLE |o--o{ ACTIVITY_LINKS : "timeline"

    DEALS {
        bigint id PK
        bigint company_id FK
        bigint pipeline_id FK
        bigint stage_id FK
        numeric amount
        text status
        timestamptz closed_at
        jsonb custom_fields
        timestamptz deleted_at
    }
    DEAL_STAGE_HISTORY {
        bigint deal_id FK
        bigint stage_id FK
        timestamptz entered_at
        timestamptz left_at
    }
    ACTIVITIES {
        bigint id PK
        text kind
        timestamptz occurred_at
    }
    TASKS {
        bigint id PK
        bigint deal_id FK
        date due_on
        timestamptz completed_at
    }
```

**Also in the schema, left out of the picture:** workspaces, users, roles, teams, emails, phone numbers, notes, sources, custom field definitions, reasons for losing, imports, links to old record IDs, and the audit log. The [schema notes](schema/README.md) show how to load it and what it leaves out.

## Nine choices people regret later

<img src="assets/stage-history.jpg" alt="One deal over 21 days: New, Demo for 5 days, Proposal, Demo again for 6 days, Proposal. If only the current stage is saved you can't tell how long the demo took. If every visit is saved, you know it took 11 days" width="100%">

| Choice | What goes wrong | What this schema does |
|---|---|---|
| **Saving only the current stage** | You can never say how long deals take or where they stall | `deal_stage_history` gets a row for every visit. The database writes it, and the app's role can't change it |
| **Making "Won" and "Lost" stages** | A lost deal no longer shows how far it got | Won and lost are a `status`. The stage stays where it was |
| **Deleting for real** | One wrong click takes the history with it | `deleted_at` hides a record. The app's role can't remove companies, people, deals, stage history or the audit log |
| **A separate table per kind of contact** | Calls, emails and notes sit in different tabs, and nobody sees the full story | One `activities` table. One email can link to three people and a deal without being copied |
| **A new column for every wish** | Hundreds of columns that nobody dares to remove | `custom_fields` on each record, checked against a list of allowed fields. If you report on one every week, make it a real column |
| **Custom fields with no rules** | "Industry", "industry" and "Indutsry" on different records | Unknown fields, wrong types and unlisted choices are refused |
| **Cleaning up duplicates later** | Two people call the same customer | One email address belongs to one person, and one website to one company. Merged records point to the one that stayed |
| **One company per person** | Someone changes jobs, and you lose the link or the history | `company_people` has a start and an end date |
| **Mixing several businesses in one database by trust alone** | One missed filter shows customers to the wrong business | Every link includes the workspace, and PostgreSQL's [row security](https://www.postgresql.org/docs/current/ddl-rowsecurity.html) hides the rest |

**A word that causes mix-ups:** in the schema, a *company* is a business you sell to. A *workspace* is a business that uses the CRM, which is you. If only one business will ever use it, you can skip the row security file.

**One trap with row security:** PostgreSQL superusers [always bypass it](https://www.postgresql.org/docs/current/ddl-rowsecurity.html). Your app needs its own, ordinary login. Invites and imports of old stage dates need a second, trusted one. The [schema notes](schema/README.md#two-logins) explain both.

---

## Try it: the example

You need Python 3.10 or newer. There's nothing to install, and nothing leaves your computer.

```bash
git clone https://github.com/slashdevhq/custom-crm-blueprint.git
cd custom-crm-blueprint
python3 example/run.py
```

It puts the reporting part of the model into SQLite, with 300 made-up deals, and answers five questions. Here's part of what it prints:

```text
2. Conversion between stages
  stage        reached  moved on  lost here  undecided  moved on %
  New              300       202         95          3        68.0
  Qualified        202       157         39          6        80.1
  Demo             157       115         32         10        78.2
  Proposal         115        81         27          7        75.0
  Negotiation       81        70          7          4        90.9

3. Average days in each stage
  stage        deals finished  avg days  deals there now  avg days so far
  New                     297       7.8                3              5.1
  Qualified               161       9.6                7              5.8
  Demo                    139      12.5               10              8.1
  Proposal                101      20.1                6              9.3
  Negotiation              77      13.4                4              7.6
```

**These numbers are made up. They aren't a benchmark.**

### How we count

Two people can get different answers from the same data. These are the choices we made:

| Question | What we count | Query |
|---|---|---|
| **What is in each stage?** | Open deals only. Each currency separately. Deals without an amount are counted, not hidden | [`01`](example/queries/01_pipeline_value.sql) |
| **How many deals move on?** | The furthest stage each deal ever reached. Open deals still at their furthest stage are undecided, and left out of the percentage | [`02`](example/queries/02_stage_conversion.sql) |
| **How long does a stage take?** | All visits by a deal added up, then averaged across deals. Deals still in the stage are shown separately | [`03`](example/queries/03_days_in_stage.sql) |
| **Which deals have no next step?** | Open deals without an unfinished task due today or later. An overdue task doesn't count | [`04`](example/queries/04_no_next_step.sql) |
| **Which sources win?** | Won divided by won plus lost. Open deals are left out of the percentage | [`05`](example/queries/05_win_rate_by_source.sql) |

**The mistake that catches most people:** a deal can have three contacts, two tasks and ten emails. Join them all at once and a $500 deal is counted many times. Each query here reduces the data to one row per deal before it adds anything up, and the tests check it.

**Be careful with small numbers.** A source with three won deals out of ten doesn't tell you much yet.

### Use your own data

Save your data as CSV files with the same names and columns as the ones in [`example/data`](example/data/), then run:

```bash
python3 example/run.py --csv path/to/your/folder
```

The loader is strict on purpose. Times look like `2026-03-31 14:05:00` in UTC, amounts are plain numbers, and each deal's stage history has to match the deal. **If your old CRM didn't keep stage changes, reports 2 and 3 won't mean much,** and you should leave them out. Your files contain customer data, so don't commit them. This repo ignores new CSV files to help prevent accidents.

---

## Who owns the data, and how do you leave?

Ask this before you sign anything, whether you buy or build.

| Ask about | If you buy | If you build |
|---|---|---|
| **The data** | Can you export all of it yourself, with notes, emails and files? | Is the database in your own account? |
| **The code** | You don't get it. That's normal | Do you own it, or is part of it licensed? Both can be fine. Get it in writing |
| **The accounts** | Who is the main admin? | Are the hosting, domain and code accounts in your company's name? |
| **Leaving** | What can you still download, and for how long, after you cancel? | Could another team take over? Is there a written guide to run it? |

**Don't assume one export button gives you everything.** This is what four well-known CRMs say in public:

| CRM | What its own help page says | Source |
|---|---|---|
| **HubSpot** | A record export downloads current property values and associations. A contact's activities, such as calls and notes, are exported in other ways | [HubSpot](https://knowledge.hubspot.com/import-and-export/export-records) |
| **Pipedrive** | Exports to Excel or CSV. Activities, notes and files linked to deals and contacts must be exported separately | [Pipedrive](https://support.pipedrive.com/en/article/exporting-data-from-pipedrive) |
| **Salesforce** | The Data Export Service makes a zip of CSV files, weekly or monthly depending on your edition | [Salesforce Trailhead](https://trailhead.salesforce.com/content/learn/modules/lex_implementation_data_management/lex_implementation_data_export) |
| **GoHighLevel** | The contact export includes only the columns you can see, and only the latest note, up to 255 characters. Past emails and texts aren't included | [HighLevel](https://help.gohighlevel.com/support/solutions/articles/48001238482-contacts-export-as-csv-upgrade) |

Their APIs may give you more. **Do a full export once a year,** open the files, and see what's missing.

---

## Common mistakes

- **Copying the old CRM.** If you rebuild every field and screen, you pay to get the same problems back.
- **Asking only the managers.** The people who type in the data decide whether it gets used.
- **Too many required fields.** People will type anything to get past them. Require only what the next step needs.
- **Stages that describe feelings.** "Interested" means something different to everyone. "Demo booked" is true or false.
- **Automating a process nobody follows.** Get people to do it by hand first.
- **Treating missing as zero.** A deal without an amount isn't worth $0. It's unknown, and reports should say so.
- **Running two systems for months.** Both end up wrong. Pick a day.
- **No owner after launch.** Someone has to decide which requests are worth building.

---

## Templates

Copy them, change them, and use them with any company.

| Template | Use it to |
|---|---|
| [Requirements worksheet](templates/01-requirements-worksheet.md) | Get clear on what you need before you talk to anyone |
| [Field inventory](templates/02-field-inventory.md) | Decide what moves from your spreadsheet or old CRM, and where it goes |
| [Data cleaning checklist](templates/03-data-cleaning-checklist.md) | Clean, test and switch over without losing anything |
| [User roles](templates/04-user-roles.md) | Agree on who can see, change and export what |
| [Questions for a development company](templates/05-questions-for-a-development-company.md) | Compare companies on the things that matter later |

---

## Common questions

**Should I build a custom CRM or buy one?**
Buy one if you sell the way most teams do. Build one if your process is what sets you apart, you've tried to make a product fit, and you can look after it for years.

**How much does a custom CRM cost?**
It depends mostly on how many systems it connects to, how messy your old data is, and whether you have rules such as HIPAA to follow. Our [three-year comparison with Salesforce](https://slashdev.io/playbooks/custom-crm-vs-salesforce-3-year-tco) shows how the costs add up. When you compare with a subscription, include upkeep for the years you plan to use it.

**Who builds custom CRMs?**
Software development companies, freelancers, or your own team. [Slashdev](https://slashdev.io), which wrote this guide, is one of those companies. Whoever you consider, ask to see a CRM they built that's in use today, and use [these questions](templates/05-questions-for-a-development-company.md).

**Can I build a CRM with AI tools or no-code?**
Yes, for a small team and simple needs, and it's a good way to find out what you want. Before real customer data goes in, have someone check the logins, permissions, backups and export.

**Can I start from this schema?**
Yes. It's under the MIT License. It's a starting point and not a finished product: there are no screens, no login and no email sync. Have a developer review it for your case.

**Is a spreadsheet enough?**
For one person with a few deals, yes. Move on when two people need to edit it, when follow-ups get missed, or when you want to know what happened last month.

**Can we keep our CRM and build only part of it?**
Yes, and it's often the best answer. Keep the CRM for contacts and deals, and build the one screen, portal or connection that's missing.

**Do we need PostgreSQL?**
No. The ideas work in any relational database, which is a database made of linked tables. This schema uses PostgreSQL features, so it needs changes to run on another one.

**What if our CRM will hold patient data?**
Then HIPAA probably applies if you're a US medical practice or work for one. A company that stores patient data for you generally has to sign a Business Associate Agreement first ([45 CFR 164.502(e)](https://www.ecfr.gov/current/title-45/section-164.502)). This schema alone doesn't make a system HIPAA-compliant. This is general information, not legal advice.

---

## How we wrote and tested this

- **The advice is our opinion,** based on building CRMs. We build them for a living, so weigh it with that in mind.
- **The schema is written from scratch** for this guide. It isn't the code of SlashCRM or of any client.
- **We loaded the schema into PostgreSQL 16 and 18** and ran 82 checks, such as trying to link a deal to another business's customer, read its data or forge the audit log. All passed. We also broke the schema on purpose in 31 ways, such as turning row security off on one table, and the checks caught all 31. We haven't tested it with a large database or in a live product.
- **The example has 27 tests.** Some compare the reports with small cases worked out by hand. Others count the demo data a second way, without SQL. We also broke the queries on purpose in 25 ways, such as counting a deal once per contact, and the tests caught all 25.
- **The product facts** come from each company's own help pages, opened on December 19, 2026. We didn't test their exports ourselves, and we don't rank CRMs.
- **All the companies, people and deals in the example are made up.**

**Found a mistake?** [Tell us](CONTRIBUTING.md).

---

## Who makes this

**[Slashdev](https://slashdev.io) is an AI-first software development company.** We build custom CRMs, extend the ones companies already use, and connect them to the rest of the business. We also built our own, SlashCRM, and run our sales on it.

| If you need | Start here |
|---|---|
| A CRM built around how you sell | [Custom CRM or Salesforce](https://slashdev.io/playbooks/custom-crm-vs-salesforce-3-year-tco) |
| A CRM for a healthcare company | [Custom CRM, HubSpot or Salesforce in healthcare](https://slashdev.io/healthcare/custom-crm-healthcare-vs-hubspot-salesforce) |
| To replace an old system step by step | [Running old and new side by side](https://slashdev.io/playbooks/side-by-side-modernizing-legacy-industry-erps) |
| To see what we've built | [Our portfolio](https://slashdev.io/our-portfolio) |

When we build from scratch, you own the code and the data. Not sure which way to go? **[Book a call](https://slashdev.io/book)**. If buying is the better answer, we'll say so.

---

## License

The guide and templates are under [CC BY 4.0](LICENSE): use them anywhere, with credit and a link to Slashdev. The code and demo data in `example/` and `schema/` are under the [MIT License](LICENSE-CODE).

HubSpot, Pipedrive, Salesforce, GoHighLevel and PostgreSQL are trademarks of their owners. Slashdev is not endorsed by them, and being named here doesn't mean they work with us.

# Field inventory for a move

List every field in your spreadsheet or old CRM, then decide what happens to it. Do this before anyone writes an import.

**How to fill in "How full":** export the data and count the rows where the field isn't empty. A field that is nearly empty is usually one nobody needs.

| Old table or tab | Old field | Example (made up) | How full | Last time anyone used it | Decision | New place | Change on the way |
|---|---|---|---|---|---|---|---|
| Contacts | Full Name | Demo Person 001 | 100% | Daily | Keep | `people.full_name` | Trim spaces |
| Contacts | E-mail | Person001@Example.com | 92% | Daily | Keep | `person_emails.email` | Lower case. One row per address |
| Contacts | Phone | (212) 555-0101 | 71% | Daily | Keep | `person_phones.phone_e164` | Write as +12125550101 |
| Contacts | Company | Demo Company 001 | 88% | Daily | Keep | `companies` and `company_people` | Match to one company, don't create a new one per row |
| Deals | Stage | 3. Proposal sent | 100% | Daily | Keep | `deals.stage_id` | Use the stage map below |
| Deals | Value | $12,000 | 64% | Weekly | Keep | `deals.amount` and `currency` | Plain number. Empty stays empty, not 0 |
| Deals | Fax follow-up | Yes | 2% | Years ago | Leave behind | Archive file only | |
| | | | | | | | |

**Decisions to choose from**

| Decision | When |
|---|---|
| Keep | People use it, or a report needs it |
| Keep as a custom field | Only some records or teams need it |
| Merge | Two fields mean the same thing |
| Turn into notes | Free text worth reading but not worth reporting on |
| Leave behind | Nobody could say what it's for. It stays in the archive file |

## Stage map

Every old stage needs one new home, including the odd ones.

| Old stage | How many deals | New status | New stage |
|---|---|---|---|
| 3. Proposal sent | | open | Proposal |
| On hold | | open | The stage it was in, plus a task with a date |
| Closed - no answer | | lost | The stage it was in, with the reason "No reply" |
| | | | |

## Don't forget what isn't in the main export

- [ ] Notes, calls and emails, with their dates and who wrote them
- [ ] Files and attachments
- [ ] Stage changes, if the old system kept them
- [ ] Who owns each record, including people who have left
- [ ] Email and text opt-outs, which must never be lost
- [ ] The old record IDs, so you can trace a record back and run the import again

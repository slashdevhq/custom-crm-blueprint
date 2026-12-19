# Data cleaning checklist

Clean before you move. A new CRM full of old mess is an old CRM.

## Before you touch anything

- [ ] Export everything, and store one untouched copy somewhere safe
- [ ] Write down the totals: companies, people, deals, open deals and their value, won deals and their value
- [ ] Pick one person who decides when two records disagree
- [ ] Work on a copy, never on the live data

## Companies

- [ ] Same company under two names (Demo Co, Demo Company LLC). Website domain is a better match than name
- [ ] Free email domains, such as gmail.com, not used as a company domain
- [ ] Test records and your own company removed

## People

- [ ] Same email twice. Compare in lower case, without spaces
- [ ] Same person with a work and a private address. Merge them by hand, not by rule
- [ ] Shared addresses, such as info@, marked as a company contact, not a person
- [ ] Phone numbers in one format, with the country code
- [ ] Names that are really an email address, or "Unknown"
- [ ] Opt-outs kept. If either duplicate opted out, the merged person has opted out

## Deals

- [ ] Open deals nobody has touched for months: close them as lost, or give them a next step
- [ ] Closed deals without a closing date
- [ ] Amounts with symbols or words in them. Empty amounts stay empty
- [ ] Monthly and yearly amounts not mixed in one column
- [ ] Every deal has an owner who still works there, or a new one
- [ ] Old stages mapped to new ones ([stage map](02-field-inventory.md#stage-map))

## Dates and text

- [ ] 03/04/2026 is March in some files and April in others. Check which, then use 2026-03-04
- [ ] One time zone for all times
- [ ] Accents and symbols still look right after export
- [ ] Choice fields have one spelling per choice

## Test import

- [ ] Import into an empty copy first
- [ ] Compare the totals with the ones you wrote down. Explain every difference
- [ ] Have each salesperson check ten records they know well
- [ ] Run the same import again. Nothing should be created twice
- [ ] Time it, so you know how long the real switch takes

## Switching over

- [ ] Agree on the moment the old system becomes read-only
- [ ] Import what changed since the test
- [ ] Check the totals again before anyone logs in
- [ ] Keep the old system readable until everyone agrees nothing is missing
- [ ] Afterwards, delete the working copies. They're full of personal data

# Nyumba Dashboard

A phone-first rental tracker for a small portfolio of apartments in Tanzania. All amounts are in TSh.

- **Properties and apartments:** each apartment shows whether it is paid up, owing, vacant or under maintenance.
- **Tenants:** contacts, ID, emergency contact, lease dates, rent and deposit, and how far they have paid.
- **Transaction log:** rent payments (M-Pesa, Tigo Pesa, Airtel Money, bank, cash) and costs in one list, grouped by month.
- **Reports:** income, costs and net by month, property and apartment.
- **Tour:** a guided walkthrough that loads sample data.

Rent paid in advance is spread across the months it covers.

## Where the data is saved

The app is a single `index.html` file with no build step.

- **On GitHub Pages**, everything is saved to a Supabase database, so the same properties appear on any phone or computer. Changes show up on your other devices straight away.
- The app is set up for one owner and asks only for a password. The first visit asks you to choose it. Behind the scenes it signs in to one fixed account, and only that account can read or change the records.
- If it ever needs to serve more people, the database already keeps each account's records separate, so adding real sign-up is a change to the sign-in screen only.
- The table, access rules and setup functions are in `supabase/schema.sql`.
- Anything saved on a phone before sign-in existed can be moved into the account with the "Move to my account" button.
- **As a Claude artifact on claude.ai**, the same file uses the artifact's own private database instead.

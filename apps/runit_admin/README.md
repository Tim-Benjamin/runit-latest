# RunIt Admin (web)

React + Vite dashboard on the same Supabase project as the apps.

```powershell
cd apps\runit_admin
npm install                      # keys come from ../../env.json automatically
npm run dev                      # http://localhost:5173
```

Pages: Overview · Live map · Orders · Runners · Customers · Commission ·
Statuses · Announcements · Campus settings (prices, hours, delivery-area
drawing) · Campus places · Admins.

Deploy (Hostinger): `npm run build`, then upload everything inside `dist/`
(including `.htaccess`) to the subdomain's folder, e.g. `admin.runitgh.com`.

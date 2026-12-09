# Baithul Madeena

Baithul Madeena is a multi-branch real-estate ERP for managing properties, customers, leasing, accounting, billing, maintenance, and branch operations. The application is split into two Git submodules:

- [`backend/`](backend/README.md): Laravel 12 REST API (PHP 8.2+).
- [`frontend/`](frontend/README.md): Angular 21 web application (Node.js 22 in CI).

## Implemented areas

- Branch-scoped customers (owners, tenants, and vendors), properties, availability, and property profiles.
- Owner and tenant agreements, installment schedules, lifecycle transitions, disputes, and additional payments.
- Inward and outward account transactions, petty cash, payment and cheque status handling, quotations, and invoices.
- Maintenance work orders, vendors, inventory, and work-order payments.
- Role- and permission-controlled administration, branch/user/role management, audit logs, and operational dashboards.
- Zaakiy ERP copilot with persistent threads, permission-scoped data tools, analytics, feedback, and human-confirmed action proposals.
- Intelligent reports with PDF output and Zaakiy-generated operational insights.

See [project status and local verification](docs/project-status.md) for the checked-in implementation snapshot, setup links, and known documentation limits.

## Local development

Start the database configured in `backend/.env`, then run the backend and frontend in separate terminals:

```bash
cd backend
composer install
php artisan serve --host=127.0.0.1 --port=8001
```

```bash
cd frontend
npm ci
npm start
```

The frontend dev server runs at `http://localhost:4200` and proxies `/api` and `/sanctum` to `http://127.0.0.1:8001`. See the [backend setup](backend/README.md) and [frontend setup](frontend/README.md) for first-run configuration and checks.

## Repository layout

`backend/` and `frontend/` are independent Git submodules. Commit changes inside the relevant submodule first, then update the submodule pointer in this repository when integrating them. CI deploys each application when its pointer changes on `dev-release`.

## Documentation

Start at [`docs/README.md`](docs/README.md) for the documentation index. Older design plans and specifications are retained under [`docs/superpowers/`](docs/superpowers/).

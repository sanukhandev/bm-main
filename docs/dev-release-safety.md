# Release safety

The dev-release workflows back up application files into the target's .deploy directory before copying a release. Backups exclude environment files, storage, Git metadata and previous backups. A failed backup stops deployment.

These archives do not include the database. Take and verify a database backup before deploying migrations. Application file copies are not atomic and restoring an archive does not reverse database migrations. Use the hosting recovery procedure to restore compatible application files and database state if needed.

The historical legacy property/agreement reset migration now stops if business records exist. Check php artisan migrate:status before deployment. If that migration is pending on a populated database, stop the release and review the migration history and data with the database owner. Do not bypass the guard or run a fresh migration against production.

Backups accumulate in .deploy. Establish a retention policy with the hosting administrator.

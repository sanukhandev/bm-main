# Property Rooms Refactor — Design

## Intent

Refactor property create, edit, and detail flows to capture a property’s rooms and the utilities provided in each room, following the supplied reference screen. The user chose one free-text utility field per room and approved a normalized `property_rooms` table.

## Goals

- Keep a property as the owner-assigned asset referenced by owner and tenant agreements.
- Let the user enter a room count and then edit one row per room: room number, additional details, and provided utilities.
- Persist rooms as child records with a property and branch relationship.
- Remove the fixed utility provider/account fields and the property-level utility JSON from the active model, API, form, and detail view.
- Keep room edits branch-scoped and save property plus room changes atomically.

## Non-goals

- Agreements will continue to reference properties; this change does not make rooms separately leasable assets.
- Utilities will not have provider enums, global reference labels, or separate per-utility records.
- This change will not delete or remap the legacy property/agreement data; the separate, already requested data-clearing migration remains responsible for that reset.

## Approaches

- **Normalized room table (selected):** one `property_rooms` record per room, with a room number, optional details, and optional free-text utilities. This supports row-level validation and future room queries while preserving the existing property identity.
- **JSON room array:** less schema work, but room records cannot be independently constrained or queried cleanly.

## Behavior and data shape

- Property creation accepts a room count. A positive count reveals that many editable rows; zero leaves the room table hidden.
- Each row contains `room_number`, `details`, and `utilities` text. Row count is derived from the rows on edit; adding/removing a room is explicit, and deleting a row is persisted on save.
- The property API accepts and returns `rooms: [{ room_number, details, utilities }]` nested with the property. Create/update validates and saves the property and its room set in one transaction.
- A new `property_rooms` table stores `id`, `property_id`, `branch_id`, `room_number` (max 100 characters), `details`, `utilities`, and timestamps. The composite property/branch foreign key enforces branch ownership; room number is unique within a property.
- Property details display the saved room rows. The property list can show the room count without changing agreement or work-order routing.
- A backend migration drops the old fixed utility columns and `utility_details_json`, and creates `property_rooms`. Existing utility data is not migrated; the preceding data-clearing migration already removes the legacy property records in the requested deployment sequence.
- Keep the current property-level fields and their meanings. Do not add screenshot-only `Region`, `FEWA ID`, `ZIP/PIN`, or `Maps` fields; the screenshot is a room-layout reference, not a request to expand the property schema.

## Scope and constraints

Update the property Angular form, model, API service, list and detail displays; Laravel property model, resource, create/update validation and controller; and database migrations. Keep current owner, agreement, availability, and branch authorization behavior. Verify with focused backend/frontend checks if requested; the workspace instruction currently says not to run tests unless asked.

## Builder decisions

- Use an optional room count that starts at zero, so land and other roomless assets remain valid.
- Limit a property to 500 rooms per request; limit room number to 100 characters and each free-text details/utilities field to 2,000 characters.
- On edit, show the existing room rows and keep the displayed count aligned with the row set; room deletion happens only when the user explicitly removes a row and saves.
- Store utilities as plain text on the room; do not parse, normalize, or constrain utility names.

# Property Rooms Refactor Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** Replace property-level utility records with editable room rows that each store a room number, details, and free-text provided utilities.

**Architecture:** Keep `properties` as the agreement-linked parent asset and persist rooms in a branch-scoped `property_rooms` table. The Laravel property endpoints accept and return a nested `rooms` array and save property/room changes atomically; Angular generates the room rows from the count on create and edits the returned row set on update.

**Tech Stack:** Laravel 12, PHP 8.2+, MySQL; Angular 21, TypeScript, Reactive Forms.

**Spec:** `docs/superpowers/specs/2026-12-09-property-rooms-design.md`

## Global Constraints

- Preserve property IDs and existing agreement/work-order relationships.
- Room data is `{ room_number: string, details?: string|null, utilities?: string|null }` nested under a property.
- Limit requests to 500 rooms; `room_number` is at most 100 characters and `details`/`utilities` are each at most 2,000 characters.
- Omitted `rooms` in a PATCH leaves saved rooms unchanged; an explicit empty array clears them.
- Reject duplicate room numbers within the submitted property room set.
- Do not add screenshot-only Region, FEWA ID, ZIP/PIN, or Maps property fields.
- Remove the old fixed utility columns and `utility_details_json` from the property API/model/schema.
- Do not run test suites unless the user asks; use syntax/build checks for this implementation.

## Review Focus

- A zero-room property remains valid; submitting an empty room list does not create placeholder rows.
- PATCH requests that omit `rooms` preserve rooms, while `rooms: []` deletes all rooms for that property.
- Duplicate or over-limit room arrays are rejected by request validation before any writes occur.
- Room rows are always read and written through the property’s branch-scoped relationship; a property cannot expose another branch’s rooms.
- Editing or removing rooms does not change the property ID used by owner agreements, tenant agreements, or work orders.

---

### Task 1: Add the room table and model

**Files:**
- Create: `backend/database/migrations/2026_12_09_000002_create_property_rooms_and_remove_legacy_utilities.php`
- Create: `backend/app/Models/PropertyRoom.php`
- Modify: `backend/app/Models/Property.php`

**Interfaces:**
- Produces: `Property::rooms(): HasMany` and a `PropertyRoom` model with `property_id`, `branch_id`, `room_number`, `details`, and `utilities`.
- Schema: unique `property_id, room_number`; composite foreign key `property_id, branch_id` to `properties.id, branch_id`.

- [x] Create `property_rooms` with a `text` column for each optional free-text field, timestamps, the property/branch composite FK, and the room-number unique constraint.
- [x] Drop `electricity_provider`, `electricity_account_number`, `cooling_provider`, `cooling_account_number`, `gas_provider`, `gas_connection_type`, `gas_connection_number`, and `utility_details_json` from `properties`.
- [x] Make `down()` refuse rollback because room values cannot be restored to the removed fixed utility schema.
- [x] Add `PropertyRoom` and the `Property::rooms()` relation; remove property utility casts and legacy utility accessors.
- [x] Run `php -l` on the new migration and model files; confirm the migration order follows the already requested `2026_12_09_000001_clear_legacy_property_agreement_data.php` migration.

### Task 2: Make property endpoints save nested rooms

**Files:**
- Modify: `backend/app/Http/Requests/Api/V1/Properties/StorePropertyRequest.php`
- Modify: `backend/app/Http/Requests/Api/V1/Properties/UpdatePropertyRequest.php`
- Modify: `backend/app/Http/Controllers/Api/V1/PropertyController.php`
- Modify: `backend/app/Http/Resources/Api/V1/PropertyResource.php`

**Interfaces:**
- Consumes: the `Property::rooms()` relationship from Task 1.
- Produces: create/update payload `rooms: Array<{room_number: string, details?: string|null, utilities?: string|null}>`; resource returns `rooms` for show, create, update, and profile responses, and `rooms_count` for list responses.

- [x] Validate `rooms` as an optional array with `max:500`; require `room_number` as a non-empty string with `max:100` and `distinct`; validate optional `details` and `utilities` as nullable strings with `max:2000`.
- [x] On create, remove `rooms` from the property fill data, then create the property and nested rooms in one transaction.
- [x] On update, leave rooms untouched when `rooms` is omitted; when present, replace the submitted room set atomically, including clearing it for `[]`.
- [x] Remove the fixed-utility normalization methods and utility fields from audit fields.
- [x] Eager-load rooms for single-property responses and include `withCount('rooms')` in property list queries; return rooms only when loaded and the count when counted.
- [x] Run `php -l` on the changed PHP files and inspect that the branch context remains enforced by existing property policies and route middleware.

### Task 3: Refactor the Angular property views

**Files:**
- Modify: `frontend/src/app/shared/models/property.models.ts`
- Modify: `frontend/src/app/features/properties/property-form.component.ts`
- Modify: `frontend/src/app/features/properties/property-detail.component.ts`
- Modify: `frontend/src/app/features/properties/properties-list.component.ts`

**Interfaces:**
- Consumes: the nested rooms resource and `rooms_count` from Task 2.
- Produces: `PropertyRoom` and `Property.rooms`; `CreatePropertyDto.rooms` uses the same three room fields as the API.

- [x] Replace `PropertyUtility` types and fixed utility properties with `PropertyRoom`, `rooms`, and optional `rooms_count`.
- [x] Replace the current Utility Details form section with a room count and table containing serial number, room number, additional details, and provided utilities; generate the requested rows when a positive count is entered.
- [x] In edit mode, populate the form from saved room rows; keep the displayed count in sync with rows, and persist explicit row additions/removals on save.
- [x] Submit the room set in the existing property create/update requests without changing owner, property identity, or location fields.
- [x] Replace the property detail utility display with the saved room table and show room count in the property list.
- [x] Run `npm run build` and inspect the form, list, and detail output for the zero-room and multi-room cases.

## Implementation status

- Completed the normalized room table/model, nested transactional property API, dynamic Angular room form, list/detail displays, agreement print sheet output, and room loading for agreement endpoints.
- PHP syntax checks, git whitespace checks, and the Angular production build pass. Test suites and visual browser inspection were not run.
- The schema migration remains unapplied; run it in the intended database environment to create `property_rooms` and remove the legacy property utility columns.
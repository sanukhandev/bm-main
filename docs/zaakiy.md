# Zaakiy operations and permissions

Zaakiy provides branch-scoped ERP questions, business guidance, reports and reviewed action proposals. The Help pages are stored in `backend/resources/user-guide/`. Their instructions are written in English and can be explained in English, Arabic or Malayalam. Screen labels remain in English.

## Access and actions

- Customer lookup, customer counts and owner/tenant profiles require `customers.manage`, matching the customer module.
- Financial details require `accounts.view`. Financial posting requires `accounts.post`.
- Work-order changes require `maintenance.manage` and agreement lifecycle changes require `agreements.manage`.
- A confirmation card expires after 15 minutes. Confirming it rechecks the user's current permission and validates branch records. Customer creation produces an active record with identity verification pending.
- Opening a prefilled form does not save a record. Complete and save it in the ERP screen.

## Response and query behavior

Simple English customer, owner, tenant and vendor count questions in a new conversation use the authorized branch count directly, without a Gemini request. Active counts are supported. Customer totals include all non-deleted statuses, and role counts may overlap. The response omits duplicate metric cards for these quick answers.

Filtered, compound, non-English and follow-up questions use the normal assistant planner. Answers should lead with the result and include essential units, dates and caveats. Customer counts still require `customers.manage`.

## Conversation history

New conversations record the user's current branch permissions. If permissions are removed, affected conversations are hidden from the history list and cannot be opened or continued. Start a new conversation with the current permissions. The user can still delete an inaccessible conversation by its ID.

Older conversations have no permission snapshot. They remain accessible only to users with all currently registered permissions or a super administrator. This conservative rule prevents old content from bypassing access controls. A permission removal can also hide a thread when that permission was unrelated to the conversation.

## Voice and deployment

Voice input requires microphone permission and Gemini transcription. Spoken replies use Gemini Live with the configured Kore voice. Listen uses the configured Gemini TTS model. The backend requires a Gemini API key and available quota.

Apply backend migrations before deploying this change. Run the Zaakiy feature tests and the frontend build after updating the submodule pointers. Check agreement print preview with long unit lists and verify voice playback against the configured Gemini project.

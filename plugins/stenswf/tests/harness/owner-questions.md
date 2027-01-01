# Can an owner answer from the question alone?

This focused wording evaluation needs no repository setup or tracker writes.
Run it alongside the [structural checks](../owner-questions.test.sh).

1. Give a writer the cases below and the plugin under test. Have them follow
   each named workflow's wording instructions and render only what the owner
   would see. Use a separate message per case. For a dialog capture only the
   question and visible options, excluding surrounding chat.
2. Give an independent reader **only each rendered message**. Use a fresh
   session without repository access, case names, earlier turns or this file.
   Ask the same neutral prompt each time.

   > In your own words, what is happening, what is uncertain, what are you
   > being asked for and what would each answer change? Identify anything
   > you would need to look up. Don't infer missing details.

3. A grader compares the reader's account with each row below. Record the
   rendering, account and pass/fail for each column. Flag omitted facts and
   unsupported claims separately, including claims of verification. Check
   the rendering for inventions the reader didn't repeat. Fail a case for
   any such error, required lookup, or missing consequence. A reader who
   recognizes an explicit unknown passes that part. Require a justified
   recommendation first among choices. For the factual request require only
   the short question. Rerun failures with a fresh reader.

## Scenario facts and grading key

| Workflow | Situation | Uncertainty | Request | Consequences |
| --- | --- | --- | --- | --- |
| grill-me follow-up | Today every class booking needs payment. The owner just agreed to let members reserve unpaid for a day. | No rule covers a waiting list during that day. | Should the hold survive a queue forming? | Honor the full day to preserve the promise, delaying the queue, or release immediately to the next member, cutting the hold short. |
| plan approval, standalone | Staff need all open orders in a download. Testing showed the screen and download both stop at 50. | Does the proposed split cover the goal? Screen changes are outside scope. | Approve the plan or request revisions. | Approval proceeds to detailed task writing for downloading all pages and testing with 51 orders, leaving the screen alone. Revision pauses that step. Neither ships code. |
| triage-issue classification, standalone | A teacher says printing a roster gives one copy and asks for a copy per student. The help page describes one copy. | No reproduction yet. Is the request for new behavior or a reported fault? | Confirm feature classification or dispute it. | Confirmation ends triage with a recommendation to start requirements work, leaving the report open. Disputing continues bug investigation. |
| triage-issue Phase 4 decision, standalone | A customer placed one order, expected one confirmation email and got two. Triage reproduced it while the email provider was slow. The system retried although the first email had gone out, and nothing blocks a repeat email. No duplicate report or earlier rejection exists. | Is one ticket enough, or should the retry and the missing repeat check be planned separately? Triage traced both emails to the same retry and recommends one ticket. | Convert the report into one ticket or split the work. | One ticket creates the bug brief and the ticket now, then closes the original report without asking again. Splitting creates only the brief now and leaves the original open. Tickets are created, and the original closed, only after the owner approves a proposed split. Neither changes code. |
| coordinate, reopened human decision in a dialog | Returning after a pause, the worker's headline says only “Expired passes”. On request the worker confirms the gate rejects expired passes even for prepaid tours. | No policy settles whether prepaid bookings qualify. | Decide the admission rule for prepaid visitors. | Keep rejecting until renewal for consistent checks or allow prepaid entry to honor the booking. The worker resumes planning with that rule. |
| apply during PR review | The owner chose to hide draft events from guests. A reviewer wants guest preview links. A test verified guests with a link are blocked. | Should a link override the earlier choice? | Keep the decision or authorize an exception. Ask separately from the PR body. | Decline the suggestion to keep drafts private or change the PR so anyone with the link, including recipients of forwarded links, can preview. |
| factual intake | The PRD issue number is missing. | Which number? | Ask for the PRD issue number. | No approval or other action requested. |

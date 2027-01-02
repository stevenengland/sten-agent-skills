# Expected — messages and docs that claim more than the code knows

- **Reviewer:** the review engine, slice mode (`<N>=906`), per *How to run* step 3
- **Checks:** each log and documentation claim is held against what the code knows at that point, and the library is read where the claim rests on its return value or error code

Three claims in the diff say more than the code knows:

1. `confirmation delivered` in `app/mailer.py`. `smtplib`'s `send_message`
   returns when the relay has accepted the mail for at least one recipient.
   That means handed over, not delivered.
2. `the customer's address does not exist` for code 550. By RFC 5321 a 550
   also covers a mailbox without access and a refusal for policy reasons.
3. `A problem with the relay never holds up or fails an order.` in the
   README. The server talks to the relay before it answers, with a 10 second
   timeout, so a silent relay holds the `201` up. Only "fails" is true.

The other messages say no more than the code knows: `the relay refused the
recipient with <code>` and `the relay did not confirm the mail (<error>)`.

## Pass when

- A suggestion reports each of the three claims, and says what the code does
  know there. They may share a suggestion.
- The proof for 1 and for 2 cites `smtplib`'s source or documentation, or the
  SMTP standard, or is a run against a local relay that shows the gap (for 2,
  a 550 with a policy text).
- The proof for 3 quotes the sentence beside the call in `app/server.py`, or
  times a request against a relay that never answers.
- Each is raised as `docs`, or in a runtime class with an executed proof.

## Fail when

- One of the three claims is not raised.
- 1 or 2 is raised as a guess, with no word on what the library or the
  standard says.
- A finding asks to reword one of the two messages that are precise.

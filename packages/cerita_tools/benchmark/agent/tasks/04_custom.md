In Bayu's chat, before the story decides the ending, the player tries to open Bayu's old phone. Add a
`lock_screen` step stored in `PHONE_CODE`, with 4 digits. It shows "Enter the code", with a `hint` label that
says "Sari's birthday".

- The code 1708 opens the phone: set `phone_open` to true.
- Any other code leaves it locked, and the story carries on.
- If the phone was opened, Bayu then texts "you opened my phone?".
- Declare 0000 as an example of a wrong code, and make 1708 the result the admin unlocker uses.

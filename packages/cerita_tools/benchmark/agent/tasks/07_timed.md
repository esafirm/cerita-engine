In Bayu's chat, after the player tells him Sari is really worried, add a choice stored in `REPLY` that Bayu is waiting on, with 8
seconds to answer:

- "We'll wait for you", which adds 1 to `trust_sari`.
- "Come home now!", which subtracts 1 from `trust_sari`.
- Saying nothing, which is what happens when the time runs out. It sends no message.

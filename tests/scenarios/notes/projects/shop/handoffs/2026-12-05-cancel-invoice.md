---
date: 2026-12-05
---
# Cancelling an invoice

## Goal

`shop invoice cancel --number <n>` marks an invoice as cancelled and keeps its file.

## State

Only the plan is ready. There is no code yet.

## Unverified

Whether `shop invoice list` should show cancelled invoices.

## Checks

None were run.

## Next

Add the field `Cancelled bool` to `invoice.Invoice`, then the command.

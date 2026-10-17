CREATE INDEX "realtime_outbox_events_publishedAt_occurredAt_idx"
  ON "realtime_outbox_events"("publishedAt", "occurredAt");

-- Initial schema and least-privilege grants for Tangguh guestbook.
-- Tables are owned by postgres; tangguh_app only receives SELECT, INSERT, and sequence USAGE.
-- Contract reference: docs/contracts/service-contract.md (A.4, AC-4.1.1, AC-4.1.2).

CREATE TABLE IF NOT EXISTS guestbook (
  id         SERIAL PRIMARY KEY,
  name       VARCHAR(32)  NOT NULL,
  message    VARCHAR(500) NOT NULL,
  backend    VARCHAR(32)  NOT NULL,
  created_at TIMESTAMPTZ  NOT NULL DEFAULT now()
);

REVOKE ALL ON SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO tangguh_app;

REVOKE ALL ON TABLE guestbook FROM PUBLIC;
GRANT SELECT, INSERT ON TABLE guestbook TO tangguh_app;
GRANT USAGE ON SEQUENCE guestbook_id_seq TO tangguh_app;

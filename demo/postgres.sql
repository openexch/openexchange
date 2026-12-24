-- Local demo only: PostgreSQL listens inside the demo's own network and trusts it.
CREATE ROLE oe_history_reader NOLOGIN;
CREATE ROLE oe_money_reader NOLOGIN;
CREATE ROLE oe_history_pruner NOLOGIN;
CREATE ROLE oe_money_check_reader NOLOGIN;
CREATE ROLE core LOGIN;
CREATE ROLE oe_gateway LOGIN IN ROLE oe_history_reader, oe_money_reader;
CREATE ROLE oe_projector LOGIN;
CREATE ROLE oe_marketdata_writer LOGIN;
CREATE DATABASE money OWNER core;
CREATE DATABASE gateway OWNER oe_gateway;
CREATE DATABASE marketdata OWNER oe_marketdata_writer;
\c gateway
GRANT USAGE, CREATE ON SCHEMA public TO oe_gateway, oe_projector;
GRANT USAGE ON SCHEMA public TO oe_history_reader;

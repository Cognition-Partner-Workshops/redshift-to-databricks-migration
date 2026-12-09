-- slice-0: land the three core tables as Delta from the federated Redshift catalog.
-- Converted from sql/ddl/02_core_tables.sql. Full reload; safe to re-run.
-- CHAR(n) columns land as STRING with the blank padding removed.
-- Redshift TIMESTAMP (no time zone) lands as TIMESTAMP_NTZ; the warehouse session is UTC.
-- DISTKEY / SORTKEY become liquid clustering keys.
CREATE SCHEMA IF NOT EXISTS migration_demo.mig_run16_slice_0;

CREATE OR REPLACE TABLE migration_demo.mig_run16_slice_0.customers (
    customer_id   INT           NOT NULL,
    customer_code STRING        NOT NULL,
    full_name     STRING        NOT NULL,
    email         STRING,
    region        STRING        NOT NULL,
    signup_date   DATE          NOT NULL,
    is_active     BOOLEAN,
    created_at    TIMESTAMP_NTZ
) CLUSTER BY (customer_id);

INSERT INTO migration_demo.mig_run16_slice_0.customers
SELECT customer_id, RTRIM(customer_code), full_name, email, RTRIM(region), signup_date,
       is_active, CAST(created_at AS TIMESTAMP_NTZ)
FROM redshift_src.core.customers;

CREATE OR REPLACE TABLE migration_demo.mig_run16_slice_0.orders (
    order_id      BIGINT        NOT NULL,
    customer_id   INT           NOT NULL,
    order_ts      TIMESTAMP_NTZ NOT NULL,
    order_status  STRING        NOT NULL,
    order_total   DECIMAL(12,2) NOT NULL,
    sales_channel STRING,
    loaded_at     TIMESTAMP_NTZ
) CLUSTER BY (order_ts, customer_id);

INSERT INTO migration_demo.mig_run16_slice_0.orders
SELECT order_id, customer_id, CAST(order_ts AS TIMESTAMP_NTZ), RTRIM(order_status), order_total,
       sales_channel, CAST(loaded_at AS TIMESTAMP_NTZ)
FROM redshift_src.core.orders;

CREATE OR REPLACE TABLE migration_demo.mig_run16_slice_0.order_items (
    order_item_id BIGINT        NOT NULL,
    order_id      BIGINT        NOT NULL,
    sku           STRING        NOT NULL,
    quantity      SMALLINT      NOT NULL,
    unit_price    DECIMAL(10,2) NOT NULL,
    discount_pct  DECIMAL(5,4)
) CLUSTER BY (order_id);

INSERT INTO migration_demo.mig_run16_slice_0.order_items
SELECT order_item_id, order_id, RTRIM(sku), quantity, unit_price, discount_pct
FROM redshift_src.core.order_items;

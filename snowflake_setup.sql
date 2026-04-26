CREATE WAREHOUSE e_commerce_wh
WITH WAREHOUSE_SIZE = 'XSMALL'
AUTO_SUSPEND = 60
AUTO_RESUME = TRUE;

USE WAREHOUSE e_commerce_wh;

CREATE DATABASE e_commerce_db;
CREATE SCHEMA e_commerce_db.default;

USE DATABASE e_commerce_db;
USE SCHEMA default;

CREATE STORAGE INTEGRATION my_s3_integration
TYPE = EXTERNAL_STAGE
STORAGE_PROVIDER = S3
ENABLED = TRUE
STORAGE_AWS_ROLE_ARN = 'STORAGE_AWS_ROLE_ARN'

STORAGE_ALLOWED_LOCATIONS = ('s3://brazilian-e-commerce-public-dataset-abdelhak-26-04-2026');

DESC INTEGRATION my_s3_integration;

CREATE STAGE my_s3_stage
  STORAGE_INTEGRATION = my_s3_integration
  URL = 's3://brazilian-e-commerce-public-dataset-abdelhak-26-04-2026'
  FILE_FORMAT = (
    TYPE = CSV
    SKIP_HEADER = 1
    FIELD_OPTIONALLY_ENCLOSED_BY = '"'
    TRIM_SPACE = TRUE
);

LIST @my_s3_stage;


CREATE TABLE customers (
    customer_id STRING,
    customer_unique_id STRING,
    customer_zip_code_prefix STRING,
    customer_city STRING,
    customer_state STRING
);
COPY INTO customers FROM @my_s3_stage/olist_customers_dataset.csv 
FILE_FORMAT = (
    TYPE = CSV
    SKIP_HEADER = 1
    FIELD_OPTIONALLY_ENCLOSED_BY = '"'
    TRIM_SPACE = TRUE
);
select * from customers;


CREATE TABLE orders (
    order_id STRING,
    customer_id STRING,
    order_status STRING,
    order_purchase_timestamp TIMESTAMP,
    order_approved_at TIMESTAMP,
    order_delivered_carrier_date TIMESTAMP,
    order_delivered_customer_date TIMESTAMP,
    order_estimated_delivery_date TIMESTAMP
);
COPY INTO orders FROM @my_s3_stage/olist_orders_dataset.csv 
FILE_FORMAT = (
    TYPE = CSV
    SKIP_HEADER = 1
    FIELD_OPTIONALLY_ENCLOSED_BY = '"'
    TRIM_SPACE = TRUE
);

CREATE TABLE order_payments (
    order_id STRING,
    payment_sequential INT,
    payment_type STRING,
    payment_installments INT,
    payment_value FLOAT
);
COPY INTO order_payments FROM @my_s3_stage/olist_order_payments_dataset.csv
FILE_FORMAT = (
    TYPE = CSV
    SKIP_HEADER = 1
    FIELD_OPTIONALLY_ENCLOSED_BY = '"'
    TRIM_SPACE = TRUE
);

CREATE TABLE order_items (
    order_id STRING,
    order_item_id INT,
    product_id STRING,
    seller_id STRING,
    shipping_limit_date TIMESTAMP,
    price FLOAT,
    freight_value FLOAT
);
COPY INTO order_items FROM @my_s3_stage/olist_order_items_dataset.csv
FILE_FORMAT = (
    TYPE = CSV
    SKIP_HEADER = 1
    FIELD_OPTIONALLY_ENCLOSED_BY = '"'
    TRIM_SPACE = TRUE
);

CREATE VIEW transactions AS
SELECT
    o.order_id,
    o.customer_id,
    o.order_purchase_timestamp,
    p.payment_value,
    i.price,
    i.freight_value
FROM orders o
JOIN order_payments p ON o.order_id = p.order_id
JOIN order_items i ON o.order_id = i.order_id;

select * from transactions;


CREATE TABLE aggregated_features AS
SELECT
    customer_id,

    SUM(payment_value) AS total_spent,

    MAX(order_purchase_timestamp) AS last_purchase_date,

    COUNT(DISTINCT order_id) AS purchase_frequency,

    AVG(payment_value) AS avg_order_value

FROM transactions
GROUP BY customer_id;


select * from aggregated_features;
# Porject : AI POWERED CUSTOMER INSIGHT

This project aims to process and clean e-commerce's data (orders, payments), train a LLM on it and build a chatbot powered by the LLM to answer your critical questions about your e-commerce website.

# Goal 

**Predict whether an order will be delivered late**

# Stack
We will use SnowFlake for data warehousing (Data Layer), AWS Sagemaker to train our LLM (Machine learning layer), and AWS Bedrock to create a generative AI (gen AI Layer)

# Get started

1. Download your datasets by following this link : https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce?resource=download
2. Create a S3 bucket on your AWS account
![screenshoots/s3_bucket_creation.png](./screenshoots/s3_bucket_creation.png)
3. extract you dataset zip folder and upload the files on s3
![](./screenshoots/s3_bucket_files_upload.png)
4. Create an account on snowFlake for free (30 days free trial) : https://signup.snowflake.com
5. After setting up the account, go and create a new Project, by clicking on "Projects"/"Workspace" tab on left panel, and clicking on "+" button and "SQL file"
![](./screenshoots/snowflake_project_creation.png)

# Creating IAM role for SnowFlake

As a best practice, it's recommended to integrate your snowflake warehouse to aws using IAM role for least previlige and short AWS credentials

For that you follow these steps : 

1. Create IAM Policy
```
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Sid": "SnowflakeS3Access",
            "Effect": "Allow",
            "Action": [
                "s3:GetObject",
                "s3:GetObjectVersion",
                "s3:ListBucket",
                "s3:GetBucketLocation",
                "s3:PutObject",
                "s3:DeleteObject"
            ],
            "Resource": [
                "S3_BUCKET_ARN",
                "S3_BUCKET_ARN/*"
            ]
        }
    ]
}
```
you give it a name : SnowflakeS3Access for example

2. Create IAM Role

Next you will create the IAM role that will be assumed by snowflake, for that :
- go to IAM roles 
- create Role
- Trusted entity : Choose `AWS account`
- leave your account selected (we will change to snowflake's account later)
- check `require external ID` checkbox, set a sample ID like `0000`
- add your created permission : `SnowflakeS3Access`
- give your role a name

3. Create s3 integration on snowflake

go back to your snowflake workspace and run this queries 
```
CREATE STORAGE INTEGRATION my_s3_integration
TYPE = EXTERNAL_STAGE
STORAGE_PROVIDER = S3
ENABLED = TRUE
STORAGE_AWS_ROLE_ARN = 'YOUR_AWS_ROLE'

STORAGE_ALLOWED_LOCATIONS = ('s3://YOUR_BUCKET_NAME');
```  

3. Describe your integration

As we said before, we should edit the IAM role to allow snowflake to access s3 by setting its IAM_USER_ARN

Run this query 
```
DESC INTEGRATION my_s3_integration;
``` 

Grap `STORAGE_AWS_IAM_USER_ARN` and `STORAGE_AWS_EXTERNAL_ID`, edit Trusted entities 
```
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "",
      "Effect": "Allow",
      "Principal": {
        "AWS": "<snowflake_user_arn>"
      },
      "Action": "sts:AssumeRole",
      "Condition": {
        "StringEquals": {
          "sts:ExternalId": "<snowflake_external_id>"
        }
      }
    }
  ]
}
```

Where : 
-  `snowflake_user_arn` is  `STORAGE_AWS_IAM_USER_ARN`
-  `snowflake_external_id` is  `STORAGE_AWS_EXTERNAL_ID`


# Configuring SnowFlake

Now we will create our snowflake warehouse, create main tables ingest data from S3 --> Snowflake

1. Create Warehouse
```
CREATE WAREHOUSE e_commerce_wh
WITH WAREHOUSE_SIZE = 'XSMALL'
AUTO_SUSPEND = 60
AUTO_RESUME = TRUE;

USE WAREHOUSE e_commerce_wh;
```
This will create and use e_commerce warehouse

2. Create Database and Schema
```
CREATE DATABASE e_commerce_db;
CREATE SCHEMA e_commerce_db.default;

USE DATABASE e_commerce_db;
USE SCHEMA default;
```

3. Create a stage

```
CREATE STAGE my_s3_stage
  STORAGE_INTEGRATION = my_s3_integration
  URL = 's3://S3_BUCKET_NAME'
  FILE_FORMAT = (
    TYPE = CSV
    SKIP_HEADER = 1
    FIELD_OPTIONALLY_ENCLOSED_BY = '"'
    TRIM_SPACE = TRUE
);
```

4. Create and load data to Tables 

```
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
```

5. Create transations view

This is our business-level fact table. 

Why we create this view ? 
In our dataset we have raw tables like custmers, orders, order_items, order_payments. This tables are not **analysis-ready**. because they are highly normalized.

```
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
```

6. Build ML-Ready table

Let's build a table that will be used by our ML for learning.

```
CREATE OR REPLACE TABLE order_delay_features AS
SELECT
    o.order_id,
    o.customer_id,

    -- 🎯 LABEL
    CASE 
        WHEN MAX(o.order_delivered_customer_date) > MAX(o.order_estimated_delivery_date) THEN 1
        ELSE 0
    END AS is_delayed,

    -- ⏱ Time features
    DATEDIFF('hour', 
        MAX(o.order_purchase_timestamp), 
        MAX(o.order_approved_at)
    ) AS approval_delay_hours,

    DATEDIFF('hour', 
        MAX(o.order_purchase_timestamp), 
        MAX(o.order_delivered_carrier_date)
    ) AS handling_time_hours,

    DATEDIFF('hour', 
        MAX(o.order_delivered_carrier_date), 
        MAX(o.order_delivered_customer_date)
    ) AS shipping_duration_hours,

    DATEDIFF('hour', 
        MAX(o.order_purchase_timestamp), 
        MAX(o.order_estimated_delivery_date)
    ) AS estimated_delivery_time,

    -- 💰 Aggregations (correct already)
    SUM(i.price) AS total_price,
    SUM(i.freight_value) AS total_freight,

    -- 💳 Payment
    MAX(p.payment_value) AS payment_value,
    MAX(p.payment_installments) AS payment_installments,

    CASE MAX(p.payment_type)
        WHEN 'credit_card' THEN 0
        WHEN 'boleto' THEN 1
        WHEN 'voucher' THEN 2
        WHEN 'debit_card' THEN 3
    END AS payment_type_encoded

FROM orders o
JOIN order_items i ON o.order_id = i.order_id
JOIN order_payments p ON o.order_id = p.order_id

WHERE 
    o.order_delivered_customer_date IS NOT NULL
    AND o.order_estimated_delivery_date IS NOT NULL

GROUP BY 
    o.order_id, 
    o.customer_id;
```

7. Cleaning Data

```
DELETE FROM order_delay_features
WHERE 
    approval_delay_hours IS NULL
    OR shipping_duration_hours IS NULL
    OR estimated_delivery_time <= 0;
```
 8. Export to S3

```
COPY INTO 's3://YOUR_BUCKET/delay_model_data/'
FROM order_delay_features
STORAGE_INTEGRATION = my_s3_integration
FILE_FORMAT = (
    TYPE = CSV
    FIELD_OPTIONALLY_ENCLOSED_BY = '"'
)
HEADER = TRUE
OVERWRITE = TRUE;
 ```



# Sage Maker

Go to your AWS account and open a sageMaker studio

![](./screenshoots/sage_mekr_setup.png)

click on notebooks section from left panel and copy the sagemaker notebook to configure and train the ML

 ![](./screenshoots/notebook.png) 


# Bedrock

Go to bedrock service on your AWS account

click on playgrounf and select a model : ``Amazon : Nove Pro 1.0``

![](./screenshoots/bedrock_select_model.png)

and start chatting....


![](./screenshoots/bedrock_chat.png)
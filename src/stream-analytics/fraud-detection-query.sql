-- =====================================================
-- Azure Transaction Data Processing Platform (ATDPP)
-- Stream Analytics Query: Real-time Fraud Detection
-- =====================================================

-- Input: transactions (Event Hub)
-- Outputs: 
--   - fraud-alerts (Event Hub)
--   - processed-transactions (Cosmos DB)
--   - transaction-metrics (Power BI)

-- =====================================================
-- 1. Parse and Enrich Transaction Data
-- =====================================================
WITH EnrichedTransactions AS (
    SELECT 
        transaction_id,
        customer_id,
        merchant_id,
        CAST(transaction_date AS datetime) as transaction_datetime,
        amount,
        currency,
        payment_method,
        card_type,
        transaction_type,
        category,
        merchant_name,
        location_country,
        location_city,
        location_state,
        ip_address,
        device_id,
        channel,
        System.Timestamp() AS processing_time,
        
        -- Extract additional time features
        DATEPART(hour, CAST(transaction_date AS datetime)) AS transaction_hour,
        DATEPART(dayofweek, CAST(transaction_date AS datetime)) AS day_of_week,
        
        -- Geolocation risk scoring
        CASE 
            WHEN location_country != 'USA' THEN 0.3
            WHEN location_country = 'USA' AND location_state IN ('NY', 'CA', 'TX', 'FL') THEN 0.1
            ELSE 0.2
        END AS geo_risk_score,
        
        -- Time-based risk scoring
        CASE 
            WHEN DATEPART(hour, CAST(transaction_date AS datetime)) BETWEEN 22 AND 6 THEN 0.2
            WHEN DATEPART(dayofweek, CAST(transaction_date AS datetime)) IN (1, 7) THEN 0.1
            ELSE 0.05
        END AS time_risk_score,
        
        -- Amount-based risk scoring
        CASE 
            WHEN amount > 5000 THEN 0.4
            WHEN amount > 1000 THEN 0.2
            WHEN amount > 500 THEN 0.1
            ELSE 0.05
        END AS amount_risk_score
        
    FROM transactions TIMESTAMP BY CAST(transaction_date AS datetime)
),

-- =====================================================
-- 2. Customer Velocity Checks (5-minute window)
-- =====================================================
CustomerVelocity AS (
    SELECT 
        customer_id,
        COUNT(*) AS transaction_count_5min,
        SUM(amount) AS total_amount_5min,
        AVG(amount) AS avg_amount_5min,
        COUNT(DISTINCT merchant_id) AS unique_merchants_5min,
        COUNT(DISTINCT location_city) AS unique_locations_5min,
        System.Timestamp() AS window_end
    FROM EnrichedTransactions
    GROUP BY customer_id, TumblingWindow(minute, 5)
),

-- =====================================================
-- 3. Customer Velocity Checks (1-hour window)
-- =====================================================
CustomerVelocityHourly AS (
    SELECT 
        customer_id,
        COUNT(*) AS transaction_count_1hr,
        SUM(amount) AS total_amount_1hr,
        COUNT(DISTINCT location_country) AS unique_countries_1hr,
        System.Timestamp() AS window_end
    FROM EnrichedTransactions
    GROUP BY customer_id, TumblingWindow(hour, 1)
),

-- =====================================================
-- 4. Merchant Risk Analysis
-- =====================================================
MerchantRisk AS (
    SELECT 
        merchant_id,
        COUNT(*) AS merchant_transaction_count,
        AVG(amount) AS merchant_avg_amount,
        STDEV(amount) AS merchant_amount_stddev,
        System.Timestamp() AS window_end
    FROM EnrichedTransactions
    GROUP BY merchant_id, TumblingWindow(minute, 15)
),

-- =====================================================
-- 5. Device and IP Analysis
-- =====================================================
DeviceRisk AS (
    SELECT 
        device_id,
        ip_address,
        COUNT(DISTINCT customer_id) AS unique_customers_per_device,
        COUNT(*) AS device_transaction_count,
        System.Timestamp() AS window_end
    FROM EnrichedTransactions
    GROUP BY device_id, ip_address, TumblingWindow(minute, 10)
),

-- =====================================================
-- 6. Combine All Risk Factors
-- =====================================================
RiskScoring AS (
    SELECT 
        et.*,
        
        -- Velocity risk factors
        COALESCE(cv5.transaction_count_5min, 0) AS velocity_5min_count,
        COALESCE(cv5.total_amount_5min, 0) AS velocity_5min_amount,
        COALESCE(cv5.unique_merchants_5min, 0) AS velocity_5min_merchants,
        COALESCE(cv5.unique_locations_5min, 0) AS velocity_5min_locations,
        
        COALESCE(cv1h.transaction_count_1hr, 0) AS velocity_1hr_count,
        COALESCE(cv1h.total_amount_1hr, 0) AS velocity_1hr_amount,
        COALESCE(cv1h.unique_countries_1hr, 0) AS velocity_1hr_countries,
        
        -- Merchant risk factors
        COALESCE(mr.merchant_transaction_count, 0) AS merchant_volume,
        COALESCE(mr.merchant_avg_amount, 0) AS merchant_avg_amount,
        COALESCE(mr.merchant_amount_stddev, 0) AS merchant_amount_variance,
        
        -- Device risk factors
        COALESCE(dr.unique_customers_per_device, 0) AS device_customer_count,
        COALESCE(dr.device_transaction_count, 0) AS device_transaction_count,
        
        -- Calculate velocity risk scores
        CASE 
            WHEN COALESCE(cv5.transaction_count_5min, 0) > 10 THEN 0.8
            WHEN COALESCE(cv5.transaction_count_5min, 0) > 5 THEN 0.4
            WHEN COALESCE(cv5.transaction_count_5min, 0) > 3 THEN 0.2
            ELSE 0.0
        END AS velocity_risk_score,
        
        CASE 
            WHEN COALESCE(cv5.unique_locations_5min, 0) > 3 THEN 0.6
            WHEN COALESCE(cv5.unique_locations_5min, 0) > 1 THEN 0.3
            ELSE 0.0
        END AS location_velocity_risk,
        
        CASE 
            WHEN COALESCE(cv1h.unique_countries_1hr, 0) > 1 THEN 0.7
            ELSE 0.0
        END AS country_velocity_risk,
        
        -- Device risk scoring
        CASE 
            WHEN COALESCE(dr.unique_customers_per_device, 0) > 5 THEN 0.5
            WHEN COALESCE(dr.unique_customers_per_device, 0) > 2 THEN 0.3
            ELSE 0.0
        END AS device_risk_score
        
    FROM EnrichedTransactions et
    LEFT JOIN CustomerVelocity cv5 ON et.customer_id = cv5.customer_id 
        AND DATEDIFF(minute, cv5.window_end, et.processing_time) BETWEEN 0 AND 5
    LEFT JOIN CustomerVelocityHourly cv1h ON et.customer_id = cv1h.customer_id 
        AND DATEDIFF(hour, cv1h.window_end, et.processing_time) BETWEEN 0 AND 1
    LEFT JOIN MerchantRisk mr ON et.merchant_id = mr.merchant_id 
        AND DATEDIFF(minute, mr.window_end, et.processing_time) BETWEEN 0 AND 15
    LEFT JOIN DeviceRisk dr ON et.device_id = dr.device_id AND et.ip_address = dr.ip_address
        AND DATEDIFF(minute, dr.window_end, et.processing_time) BETWEEN 0 AND 10
),

-- =====================================================
-- 7. Final Fraud Score Calculation
-- =====================================================
FinalScoring AS (
    SELECT 
        *,
        -- Calculate composite fraud score (0-1 scale)
        LEAST(1.0, 
            geo_risk_score + 
            time_risk_score + 
            amount_risk_score + 
            velocity_risk_score + 
            location_velocity_risk + 
            country_velocity_risk + 
            device_risk_score
        ) AS fraud_score,
        
        -- Determine fraud classification
        CASE 
            WHEN (geo_risk_score + time_risk_score + amount_risk_score + 
                  velocity_risk_score + location_velocity_risk + 
                  country_velocity_risk + device_risk_score) >= 0.8 THEN 'HIGH_RISK'
            WHEN (geo_risk_score + time_risk_score + amount_risk_score + 
                  velocity_risk_score + location_velocity_risk + 
                  country_velocity_risk + device_risk_score) >= 0.5 THEN 'MEDIUM_RISK'
            WHEN (geo_risk_score + time_risk_score + amount_risk_score + 
                  velocity_risk_score + location_velocity_risk + 
                  country_velocity_risk + device_risk_score) >= 0.3 THEN 'LOW_RISK'
            ELSE 'NORMAL'
        END AS risk_category,
        
        -- Determine if transaction should be flagged
        CASE 
            WHEN (geo_risk_score + time_risk_score + amount_risk_score + 
                  velocity_risk_score + location_velocity_risk + 
                  country_velocity_risk + device_risk_score) >= 0.7 THEN 1
            ELSE 0
        END AS is_flagged_fraud
        
    FROM RiskScoring
)

-- =====================================================
-- OUTPUT 1: High-Risk Transactions to Fraud Alerts
-- =====================================================
SELECT 
    transaction_id,
    customer_id,
    merchant_id,
    amount,
    currency,
    fraud_score,
    risk_category,
    'REAL_TIME_DETECTION' AS alert_type,
    'High fraud score detected' AS alert_reason,
    processing_time AS alert_timestamp,
    
    -- Risk factor breakdown
    geo_risk_score,
    time_risk_score,
    amount_risk_score,
    velocity_risk_score,
    location_velocity_risk,
    country_velocity_risk,
    device_risk_score,
    
    -- Context information
    velocity_5min_count,
    velocity_5min_amount,
    velocity_1hr_count,
    unique_countries_1hr,
    device_customer_count
    
INTO [fraud-alerts]
FROM FinalScoring
WHERE is_flagged_fraud = 1;

-- =====================================================
-- OUTPUT 2: All Processed Transactions to Cosmos DB
-- =====================================================
SELECT 
    transaction_id,
    customer_id,
    merchant_id,
    transaction_datetime,
    amount,
    currency,
    payment_method,
    card_type,
    transaction_type,
    category,
    merchant_name,
    location_country,
    location_city,
    location_state,
    channel,
    fraud_score,
    risk_category,
    is_flagged_fraud,
    processing_time,
    
    -- Additional enriched fields
    transaction_hour,
    day_of_week,
    velocity_5min_count,
    velocity_1hr_count
    
INTO [processed-transactions]
FROM FinalScoring;

-- =====================================================
-- OUTPUT 3: Real-time Metrics to Power BI
-- =====================================================
SELECT 
    System.Timestamp() AS metric_timestamp,
    COUNT(*) AS total_transactions,
    SUM(amount) AS total_amount,
    AVG(amount) AS avg_amount,
    AVG(fraud_score) AS avg_fraud_score,
    SUM(CASE WHEN is_flagged_fraud = 1 THEN 1 ELSE 0 END) AS flagged_transactions,
    SUM(CASE WHEN risk_category = 'HIGH_RISK' THEN 1 ELSE 0 END) AS high_risk_count,
    SUM(CASE WHEN risk_category = 'MEDIUM_RISK' THEN 1 ELSE 0 END) AS medium_risk_count,
    SUM(CASE WHEN risk_category = 'LOW_RISK' THEN 1 ELSE 0 END) AS low_risk_count,
    COUNT(DISTINCT customer_id) AS unique_customers,
    COUNT(DISTINCT merchant_id) AS unique_merchants,
    COUNT(DISTINCT location_country) AS unique_countries
    
INTO [transaction-metrics]
FROM FinalScoring
GROUP BY TumblingWindow(minute, 1);
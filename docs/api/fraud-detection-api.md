# Fraud Detection API Documentation

## Overview

The Azure Transaction Data Processing Platform (ATDPP) Fraud Detection API provides real-time fraud scoring capabilities for financial transactions. This RESTful API uses advanced machine learning models to assess transaction risk and detect potentially fraudulent activities.

## Base URL

```
https://your-api-domain.com/api/v1
```

## Authentication

The API uses Bearer token authentication. Include your API token in the Authorization header:

```http
Authorization: Bearer YOUR_API_TOKEN
```

## Rate Limits

- **Single Transaction Scoring**: 1000 requests per minute
- **Batch Transaction Scoring**: 100 requests per minute (max 100 transactions per batch)
- **Model Metrics**: 60 requests per minute

## API Endpoints

### 1. Health Check

Check the API service health and model status.

**Endpoint:** `GET /health`

**Response:**
```json
{
  "status": "healthy",
  "timestamp": "2024-01-15T10:30:00Z",
  "model_loaded": true,
  "model_version": "1.0.0",
  "uptime_seconds": 3600.0
}
```

### 2. Score Single Transaction

Score a single transaction for fraud risk.

**Endpoint:** `POST /fraud/score`

**Request Body:**
```json
{
  "transaction_id": "tx_123456",
  "customer_id": "cust_7890",
  "merchant_id": "merch_456",
  "amount": 150.75,
  "currency": "USD",
  "timestamp": "2024-01-15T10:30:00Z",
  "category": "FOOD_GROCERY",
  "merchant_country": "US"
}
```

**Response:**
```json
{
  "transaction_id": "tx_123456",
  "fraud_score": 0.234,
  "risk_category": "LOW",
  "is_suspicious": false,
  "model_version": "1.0.0",
  "scored_at": "2024-01-15T10:30:01Z",
  "details": {
    "processing_time_ms": 45.2,
    "features_used": 12,
    "model_type": "ensemble"
  }
}
```

### 3. Score Batch Transactions

Score multiple transactions in a single request.

**Endpoint:** `POST /fraud/score/batch`

**Request Body:**
```json
{
  "transactions": [
    {
      "transaction_id": "tx_123456",
      "customer_id": "cust_7890",
      "merchant_id": "merch_456",
      "amount": 150.75,
      "currency": "USD",
      "timestamp": "2024-01-15T10:30:00Z",
      "category": "FOOD_GROCERY"
    },
    {
      "transaction_id": "tx_123457",
      "customer_id": "cust_7891",
      "merchant_id": "merch_457",
      "amount": 2500.00,
      "currency": "USD",
      "timestamp": "2024-01-15T10:31:00Z",
      "category": "LARGE_PURCHASE"
    }
  ]
}
```

**Response:**
```json
{
  "results": [
    {
      "transaction_id": "tx_123456",
      "fraud_score": 0.234,
      "risk_category": "LOW",
      "is_suspicious": false,
      "model_version": "1.0.0",
      "scored_at": "2024-01-15T10:30:01Z",
      "details": {
        "batch_id": "batch_1642248601",
        "features_used": 12
      }
    },
    {
      "transaction_id": "tx_123457",
      "fraud_score": 0.756,
      "risk_category": "HIGH",
      "is_suspicious": true,
      "model_version": "1.0.0",
      "scored_at": "2024-01-15T10:30:01Z",
      "details": {
        "batch_id": "batch_1642248601",
        "features_used": 12
      }
    }
  ],
  "batch_id": "batch_1642248601",
  "processed_count": 2,
  "processing_time_ms": 78.5
}
```

### 4. Get Model Metrics

Retrieve fraud detection model performance metrics.

**Endpoint:** `GET /model/metrics`

**Response:**
```json
{
  "model_version": "1.0.0",
  "feature_count": 12,
  "feature_importance": {
    "amount": 0.245,
    "hour": 0.156,
    "customer_risk_score": 0.134,
    "merchant_risk_score": 0.123,
    "amount_log": 0.098,
    "day_of_week": 0.087,
    "currency_encoded": 0.076,
    "is_weekend": 0.045,
    "is_night": 0.036
  },
  "last_trained": "2024-01-10T08:00:00Z"
}
```

### 5. Trigger Model Retraining

Initiate model retraining process (asynchronous).

**Endpoint:** `POST /model/retrain`

**Response:**
```json
{
  "message": "Model retraining initiated",
  "timestamp": "2024-01-15T10:30:00Z"
}
```

## Request/Response Models

### TransactionRequest

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| transaction_id | string | Yes | Unique transaction identifier |
| customer_id | string | Yes | Customer identifier |
| merchant_id | string | Yes | Merchant identifier |
| amount | number | Yes | Transaction amount (must be > 0) |
| currency | string | Yes | Transaction currency (ISO 4217) |
| timestamp | string | Yes | Transaction timestamp (ISO 8601) |
| category | string | No | Transaction category |
| merchant_country | string | No | Merchant country code (ISO 3166) |

### FraudScore

| Field | Type | Description |
|-------|------|-------------|
| transaction_id | string | Transaction identifier |
| fraud_score | number | Fraud probability (0.0 - 1.0) |
| risk_category | string | Risk level: LOW, MEDIUM, HIGH |
| is_suspicious | boolean | Whether transaction is flagged as suspicious |
| model_version | string | Model version used for scoring |
| scored_at | string | Scoring timestamp |
| details | object | Additional scoring information |

## Risk Categories

| Category | Fraud Score Range | Description |
|----------|-------------------|-------------|
| LOW | 0.0 - 0.3 | Low fraud risk, approve transaction |
| MEDIUM | 0.3 - 0.7 | Medium fraud risk, may require review |
| HIGH | 0.7 - 1.0 | High fraud risk, block or investigate |

## Error Responses

### 400 Bad Request
```json
{
  "error": "Invalid request data",
  "status_code": 400,
  "timestamp": "2024-01-15T10:30:00Z",
  "details": {
    "field": "amount",
    "message": "Amount must be greater than 0"
  }
}
```

### 401 Unauthorized
```json
{
  "error": "Invalid authentication token",
  "status_code": 401,
  "timestamp": "2024-01-15T10:30:00Z"
}
```

### 429 Too Many Requests
```json
{
  "error": "Rate limit exceeded",
  "status_code": 429,
  "timestamp": "2024-01-15T10:30:00Z",
  "retry_after": 60
}
```

### 503 Service Unavailable
```json
{
  "error": "Fraud detection model not available",
  "status_code": 503,
  "timestamp": "2024-01-15T10:30:00Z"
}
```

## Code Examples

### Python

```python
import requests
import json

# API configuration
API_BASE_URL = "https://your-api-domain.com/api/v1"
API_TOKEN = "your-api-token"

headers = {
    "Authorization": f"Bearer {API_TOKEN}",
    "Content-Type": "application/json"
}

# Score a single transaction
transaction_data = {
    "transaction_id": "tx_123456",
    "customer_id": "cust_7890",
    "merchant_id": "merch_456",
    "amount": 150.75,
    "currency": "USD",
    "timestamp": "2024-01-15T10:30:00Z",
    "category": "FOOD_GROCERY"
}

response = requests.post(
    f"{API_BASE_URL}/fraud/score",
    headers=headers,
    json=transaction_data
)

if response.status_code == 200:
    fraud_result = response.json()
    print(f"Fraud Score: {fraud_result['fraud_score']}")
    print(f"Risk Category: {fraud_result['risk_category']}")
else:
    print(f"Error: {response.status_code} - {response.text}")
```

### JavaScript/Node.js

```javascript
const axios = require('axios');

const API_BASE_URL = 'https://your-api-domain.com/api/v1';
const API_TOKEN = 'your-api-token';

const headers = {
    'Authorization': `Bearer ${API_TOKEN}`,
    'Content-Type': 'application/json'
};

// Score a single transaction
const transactionData = {
    transaction_id: 'tx_123456',
    customer_id: 'cust_7890',
    merchant_id: 'merch_456',
    amount: 150.75,
    currency: 'USD',
    timestamp: '2024-01-15T10:30:00Z',
    category: 'FOOD_GROCERY'
};

axios.post(`${API_BASE_URL}/fraud/score`, transactionData, { headers })
    .then(response => {
        const fraudResult = response.data;
        console.log(`Fraud Score: ${fraudResult.fraud_score}`);
        console.log(`Risk Category: ${fraudResult.risk_category}`);
    })
    .catch(error => {
        console.error(`Error: ${error.response.status} - ${error.response.data}`);
    });
```

### cURL

```bash
# Score a single transaction
curl -X POST "https://your-api-domain.com/api/v1/fraud/score" \
  -H "Authorization: Bearer your-api-token" \
  -H "Content-Type: application/json" \
  -d '{
    "transaction_id": "tx_123456",
    "customer_id": "cust_7890",
    "merchant_id": "merch_456",
    "amount": 150.75,
    "currency": "USD",
    "timestamp": "2024-01-15T10:30:00Z",
    "category": "FOOD_GROCERY"
  }'

# Check API health
curl -X GET "https://your-api-domain.com/api/v1/health" \
  -H "Authorization: Bearer your-api-token"
```

## Integration Guidelines

### Real-time Integration

For real-time transaction processing:

1. **Timeout Configuration**: Set appropriate timeouts (recommended: 5-10 seconds)
2. **Retry Logic**: Implement exponential backoff for failed requests
3. **Circuit Breaker**: Use circuit breaker pattern for resilience
4. **Caching**: Cache model results for identical transactions (short TTL)

### Batch Processing

For batch processing scenarios:

1. **Batch Size**: Optimal batch size is 50-100 transactions
2. **Parallel Processing**: Process multiple batches in parallel
3. **Error Handling**: Handle partial batch failures gracefully
4. **Progress Tracking**: Track processing progress for large datasets

### Security Best Practices

1. **Token Management**: Rotate API tokens regularly
2. **HTTPS Only**: Always use HTTPS for API calls
3. **Data Encryption**: Encrypt sensitive transaction data
4. **Audit Logging**: Log all API interactions for compliance

## Monitoring and Observability

### Metrics to Monitor

- **Response Time**: API response latency
- **Error Rate**: Percentage of failed requests
- **Fraud Detection Rate**: Percentage of transactions flagged as fraudulent
- **Model Performance**: Accuracy and precision metrics

### Health Checks

Implement regular health checks:

```python
def check_api_health():
    try:
        response = requests.get(f"{API_BASE_URL}/health", headers=headers, timeout=5)
        return response.status_code == 200 and response.json()['model_loaded']
    except:
        return False
```

## Support and Troubleshooting

### Common Issues

1. **Model Not Available (503)**: Check model deployment status
2. **High Latency**: Monitor system resources and scaling
3. **Authentication Errors**: Verify API token validity
4. **Rate Limiting**: Implement proper request throttling

### Contact Information

- **Technical Support**: support@company.com
- **API Issues**: api-support@company.com
- **Emergency**: +1-800-SUPPORT

### SLA

- **Availability**: 99.9% uptime
- **Response Time**: < 100ms (95th percentile)
- **Support Response**: < 4 hours for critical issues

## Changelog

### Version 1.0.0 (2024-01-15)
- Initial API release
- Single and batch transaction scoring
- Model metrics endpoint
- Health check endpoint

### Upcoming Features
- Real-time model updates
- Custom model training
- Advanced analytics endpoints
- Webhook notifications
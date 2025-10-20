"""
Azure Transaction Data Processing Platform (ATDPP)
Fraud Detection REST API

FastAPI-based REST API for real-time fraud detection scoring
"""

from fastapi import FastAPI, HTTPException, Depends, BackgroundTasks
from fastapi.middleware.cors import CORSMiddleware
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from pydantic import BaseModel, Field, validator
from typing import List, Dict, Any, Optional
import pandas as pd
import numpy as np
from datetime import datetime, timezone
import logging
import json
import os
import asyncio
from contextlib import asynccontextmanager

# Import our fraud detection model
from ml_models.fraud_detection_model import FraudDetectionModel

# Configure logging
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

# Global model instance
fraud_model = None

@asynccontextmanager
async def lifespan(app: FastAPI):
    """Application lifespan manager"""
    global fraud_model
    
    # Startup
    logger.info("Starting Fraud Detection API")
    
    # Load the fraud detection model
    model_path = os.getenv('FRAUD_MODEL_PATH', 'models/fraud_detection_model.pkl')
    
    try:
        fraud_model = FraudDetectionModel()
        if os.path.exists(model_path):
            fraud_model.load_model(model_path)
            logger.info(f"Loaded fraud detection model from {model_path}")
        else:
            logger.warning(f"Model file not found at {model_path}, using default model")
            # In production, you might want to download from Azure ML or blob storage
            
    except Exception as e:
        logger.error(f"Failed to load fraud detection model: {str(e)}")
        # Initialize with default model for demo purposes
        fraud_model = FraudDetectionModel()
    
    yield
    
    # Shutdown
    logger.info("Shutting down Fraud Detection API")

# Initialize FastAPI app
app = FastAPI(
    title="Azure Transaction Data Processing Platform - Fraud Detection API",
    description="Real-time fraud detection API for transaction processing",
    version="1.0.0",
    lifespan=lifespan
)

# Add CORS middleware
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],  # In production, specify allowed origins
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Security
security = HTTPBearer()

# Pydantic models for request/response
class TransactionRequest(BaseModel):
    """Transaction data for fraud detection"""
    transaction_id: str = Field(..., description="Unique transaction identifier")
    customer_id: str = Field(..., description="Customer identifier")
    merchant_id: str = Field(..., description="Merchant identifier")
    amount: float = Field(..., gt=0, description="Transaction amount")
    currency: str = Field(..., description="Transaction currency")
    timestamp: str = Field(..., description="Transaction timestamp (ISO format)")
    category: Optional[str] = Field(None, description="Transaction category")
    merchant_country: Optional[str] = Field(None, description="Merchant country code")
    
    @validator('timestamp')
    def validate_timestamp(cls, v):
        try:
            datetime.fromisoformat(v.replace('Z', '+00:00'))
            return v
        except ValueError:
            raise ValueError('Invalid timestamp format. Use ISO format.')
    
    @validator('currency')
    def validate_currency(cls, v):
        valid_currencies = ['USD', 'EUR', 'GBP', 'JPY', 'CAD', 'AUD', 'CHF', 'CNY']
        if v.upper() not in valid_currencies:
            logger.warning(f"Unusual currency detected: {v}")
        return v.upper()

class FraudScore(BaseModel):
    """Fraud detection result"""
    transaction_id: str
    fraud_score: float = Field(..., ge=0, le=1, description="Fraud probability (0-1)")
    risk_category: str = Field(..., description="Risk category: LOW, MEDIUM, HIGH")
    is_suspicious: bool = Field(..., description="Whether transaction is flagged as suspicious")
    model_version: str = Field(..., description="Model version used for scoring")
    scored_at: str = Field(..., description="Scoring timestamp")
    details: Dict[str, Any] = Field(..., description="Additional scoring details")

class BatchTransactionRequest(BaseModel):
    """Batch transaction request"""
    transactions: List[TransactionRequest] = Field(..., max_items=100)

class BatchFraudResponse(BaseModel):
    """Batch fraud detection response"""
    results: List[FraudScore]
    batch_id: str
    processed_count: int
    processing_time_ms: float

class HealthResponse(BaseModel):
    """Health check response"""
    status: str
    timestamp: str
    model_loaded: bool
    model_version: Optional[str]
    uptime_seconds: float

class ModelMetrics(BaseModel):
    """Model performance metrics"""
    model_version: str
    feature_count: int
    feature_importance: Dict[str, float]
    last_trained: Optional[str]

# Dependency for authentication
async def get_current_user(credentials: HTTPAuthorizationCredentials = Depends(security)):
    """Validate API token (simplified for demo)"""
    # In production, implement proper JWT validation
    token = credentials.credentials
    if token != os.getenv('API_TOKEN', 'demo-token'):
        raise HTTPException(status_code=401, detail="Invalid authentication token")
    return {"user": "api_user"}

# API Routes
@app.get("/", response_model=Dict[str, str])
async def root():
    """Root endpoint"""
    return {
        "service": "Azure Transaction Data Processing Platform - Fraud Detection API",
        "version": "1.0.0",
        "status": "running",
        "timestamp": datetime.now(timezone.utc).isoformat()
    }

@app.get("/health", response_model=HealthResponse)
async def health_check():
    """Health check endpoint"""
    global fraud_model
    
    return HealthResponse(
        status="healthy",
        timestamp=datetime.now(timezone.utc).isoformat(),
        model_loaded=fraud_model is not None and fraud_model.is_trained,
        model_version=fraud_model.model_version if fraud_model else None,
        uptime_seconds=0.0  # Would track actual uptime in production
    )

@app.post("/fraud/score", response_model=FraudScore)
async def score_transaction(
    transaction: TransactionRequest,
    background_tasks: BackgroundTasks,
    current_user: dict = Depends(get_current_user)
):
    """Score a single transaction for fraud risk"""
    global fraud_model
    
    if not fraud_model or not fraud_model.is_trained:
        raise HTTPException(status_code=503, detail="Fraud detection model not available")
    
    try:
        start_time = datetime.now()
        
        # Convert request to DataFrame
        transaction_data = pd.DataFrame([transaction.dict()])
        
        # Get fraud prediction
        result = fraud_model.predict(transaction_data)
        
        # Extract results
        fraud_score = float(result['fraud_score'].iloc[0])
        risk_category = str(result['risk_category'].iloc[0])
        
        # Determine if suspicious
        is_suspicious = fraud_score > 0.5
        
        # Prepare response
        response = FraudScore(
            transaction_id=transaction.transaction_id,
            fraud_score=fraud_score,
            risk_category=risk_category,
            is_suspicious=is_suspicious,
            model_version=fraud_model.model_version,
            scored_at=datetime.now(timezone.utc).isoformat(),
            details={
                "processing_time_ms": (datetime.now() - start_time).total_seconds() * 1000,
                "features_used": len(fraud_model.feature_columns),
                "model_type": "ensemble" if fraud_model.random_forest else "unsupervised"
            }
        )
        
        # Log suspicious transactions
        if is_suspicious:
            background_tasks.add_task(log_suspicious_transaction, transaction, fraud_score)
        
        logger.info(f"Scored transaction {transaction.transaction_id}: {fraud_score:.3f}")
        
        return response
        
    except Exception as e:
        logger.error(f"Error scoring transaction {transaction.transaction_id}: {str(e)}")
        raise HTTPException(status_code=500, detail=f"Fraud scoring failed: {str(e)}")

@app.post("/fraud/score/batch", response_model=BatchFraudResponse)
async def score_transactions_batch(
    batch_request: BatchTransactionRequest,
    background_tasks: BackgroundTasks,
    current_user: dict = Depends(get_current_user)
):
    """Score multiple transactions for fraud risk"""
    global fraud_model
    
    if not fraud_model or not fraud_model.is_trained:
        raise HTTPException(status_code=503, detail="Fraud detection model not available")
    
    try:
        start_time = datetime.now()
        batch_id = f"batch_{int(start_time.timestamp())}"
        
        # Convert requests to DataFrame
        transactions_data = pd.DataFrame([tx.dict() for tx in batch_request.transactions])
        
        # Get fraud predictions
        results = fraud_model.predict(transactions_data)
        
        # Prepare response
        fraud_scores = []
        suspicious_count = 0
        
        for idx, row in results.iterrows():
            fraud_score = float(row['fraud_score'])
            risk_category = str(row['risk_category'])
            is_suspicious = fraud_score > 0.5
            
            if is_suspicious:
                suspicious_count += 1
            
            fraud_scores.append(FraudScore(
                transaction_id=row['transaction_id'],
                fraud_score=fraud_score,
                risk_category=risk_category,
                is_suspicious=is_suspicious,
                model_version=fraud_model.model_version,
                scored_at=datetime.now(timezone.utc).isoformat(),
                details={
                    "batch_id": batch_id,
                    "features_used": len(fraud_model.feature_columns)
                }
            ))
        
        processing_time = (datetime.now() - start_time).total_seconds() * 1000
        
        # Log batch processing
        background_tasks.add_task(
            log_batch_processing, 
            batch_id, 
            len(batch_request.transactions), 
            suspicious_count,
            processing_time
        )
        
        response = BatchFraudResponse(
            results=fraud_scores,
            batch_id=batch_id,
            processed_count=len(fraud_scores),
            processing_time_ms=processing_time
        )
        
        logger.info(f"Processed batch {batch_id}: {len(fraud_scores)} transactions, {suspicious_count} suspicious")
        
        return response
        
    except Exception as e:
        logger.error(f"Error processing batch: {str(e)}")
        raise HTTPException(status_code=500, detail=f"Batch fraud scoring failed: {str(e)}")

@app.get("/model/metrics", response_model=ModelMetrics)
async def get_model_metrics(current_user: dict = Depends(get_current_user)):
    """Get model performance metrics"""
    global fraud_model
    
    if not fraud_model or not fraud_model.is_trained:
        raise HTTPException(status_code=503, detail="Fraud detection model not available")
    
    try:
        feature_importance = fraud_model.get_feature_importance()
        
        return ModelMetrics(
            model_version=fraud_model.model_version,
            feature_count=len(fraud_model.feature_columns),
            feature_importance=feature_importance,
            last_trained=None  # Would track in production
        )
        
    except Exception as e:
        logger.error(f"Error getting model metrics: {str(e)}")
        raise HTTPException(status_code=500, detail=f"Failed to get model metrics: {str(e)}")

@app.post("/model/retrain")
async def retrain_model(
    background_tasks: BackgroundTasks,
    current_user: dict = Depends(get_current_user)
):
    """Trigger model retraining (async)"""
    # In production, this would trigger an Azure ML pipeline
    background_tasks.add_task(retrain_model_task)
    
    return {
        "message": "Model retraining initiated",
        "timestamp": datetime.now(timezone.utc).isoformat()
    }

# Background tasks
async def log_suspicious_transaction(transaction: TransactionRequest, fraud_score: float):
    """Log suspicious transaction for investigation"""
    log_entry = {
        "timestamp": datetime.now(timezone.utc).isoformat(),
        "transaction_id": transaction.transaction_id,
        "customer_id": transaction.customer_id,
        "amount": transaction.amount,
        "fraud_score": fraud_score,
        "alert_type": "SUSPICIOUS_TRANSACTION"
    }
    
    # In production, send to monitoring system or database
    logger.warning(f"FRAUD ALERT: {json.dumps(log_entry)}")

async def log_batch_processing(batch_id: str, total_count: int, suspicious_count: int, processing_time: float):
    """Log batch processing metrics"""
    log_entry = {
        "timestamp": datetime.now(timezone.utc).isoformat(),
        "batch_id": batch_id,
        "total_transactions": total_count,
        "suspicious_transactions": suspicious_count,
        "processing_time_ms": processing_time,
        "throughput_tps": total_count / (processing_time / 1000) if processing_time > 0 else 0
    }
    
    logger.info(f"BATCH PROCESSED: {json.dumps(log_entry)}")

async def retrain_model_task():
    """Background task for model retraining"""
    try:
        logger.info("Starting model retraining task")
        
        # Simulate model retraining
        await asyncio.sleep(5)  # Simulate training time
        
        # In production, this would:
        # 1. Fetch latest training data from data lake
        # 2. Trigger Azure ML training pipeline
        # 3. Validate new model performance
        # 4. Deploy new model if performance is better
        
        logger.info("Model retraining completed successfully")
        
    except Exception as e:
        logger.error(f"Model retraining failed: {str(e)}")

# Error handlers
@app.exception_handler(HTTPException)
async def http_exception_handler(request, exc):
    """Custom HTTP exception handler"""
    return {
        "error": exc.detail,
        "status_code": exc.status_code,
        "timestamp": datetime.now(timezone.utc).isoformat()
    }

if __name__ == "__main__":
    import uvicorn
    
    # Run the API server
    uvicorn.run(
        "fraud-detection-api:app",
        host="0.0.0.0",
        port=8000,
        reload=True,
        log_level="info"
    )
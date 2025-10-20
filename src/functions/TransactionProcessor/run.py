"""
Azure Transaction Data Processing Platform (ATDPP)
Transaction Processor Azure Function

This function processes incoming transaction events from Event Hub,
performs real-time validation, fraud detection, and stores processed
transactions in Cosmos DB.
"""

import json
import logging
import uuid
from datetime import datetime, timezone
from typing import List, Dict, Any
import azure.functions as func
import requests
import hashlib
import re

# Configure logging
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

class TransactionProcessor:
    """Main transaction processing class"""
    
    def __init__(self):
        self.fraud_threshold = 0.7
        self.max_daily_amount = 10000.0
        self.velocity_check_minutes = 5
        self.max_velocity_count = 10
        
    def process_transaction(self, transaction_data: Dict[str, Any]) -> Dict[str, Any]:
        """
        Process a single transaction with validation and fraud detection
        
        Args:
            transaction_data: Raw transaction data from Event Hub
            
        Returns:
            Processed transaction with fraud score and validation results
        """
        try:
            # Generate unique transaction ID if not present
            if 'transaction_id' not in transaction_data:
                transaction_data['transaction_id'] = str(uuid.uuid4())
            
            # Add processing timestamp
            transaction_data['processed_at'] = datetime.now(timezone.utc).isoformat()
            
            # Validate transaction data
            validation_result = self._validate_transaction(transaction_data)
            transaction_data['validation'] = validation_result
            
            # Perform fraud detection
            fraud_score = self._calculate_fraud_score(transaction_data)
            transaction_data['fraud_score'] = fraud_score
            transaction_data['is_suspicious'] = fraud_score > self.fraud_threshold
            
            # Enrich transaction data
            enriched_data = self._enrich_transaction(transaction_data)
            
            # Set transaction status
            enriched_data['status'] = self._determine_status(enriched_data)
            
            logger.info(f"Processed transaction {enriched_data['transaction_id']} with fraud score {fraud_score}")
            
            return enriched_data
            
        except Exception as e:
            logger.error(f"Error processing transaction: {str(e)}")
            transaction_data['error'] = str(e)
            transaction_data['status'] = 'error'
            return transaction_data
    
    def _validate_transaction(self, transaction: Dict[str, Any]) -> Dict[str, Any]:
        """Validate transaction data integrity and business rules"""
        validation_result = {
            'is_valid': True,
            'errors': [],
            'warnings': []
        }
        
        # Required fields validation
        required_fields = ['customer_id', 'merchant_id', 'amount', 'currency', 'timestamp']
        for field in required_fields:
            if field not in transaction or transaction[field] is None:
                validation_result['errors'].append(f"Missing required field: {field}")
                validation_result['is_valid'] = False
        
        # Amount validation
        if 'amount' in transaction:
            try:
                amount = float(transaction['amount'])
                if amount <= 0:
                    validation_result['errors'].append("Amount must be positive")
                    validation_result['is_valid'] = False
                elif amount > 50000:  # Large transaction warning
                    validation_result['warnings'].append("Large transaction amount")
            except (ValueError, TypeError):
                validation_result['errors'].append("Invalid amount format")
                validation_result['is_valid'] = False
        
        # Currency validation
        if 'currency' in transaction:
            valid_currencies = ['USD', 'EUR', 'GBP', 'JPY', 'CAD', 'AUD']
            if transaction['currency'] not in valid_currencies:
                validation_result['warnings'].append(f"Unusual currency: {transaction['currency']}")
        
        # Customer ID validation
        if 'customer_id' in transaction:
            if not re.match(r'^[A-Za-z0-9-_]{8,50}$', str(transaction['customer_id'])):
                validation_result['errors'].append("Invalid customer ID format")
                validation_result['is_valid'] = False
        
        return validation_result
    
    def _calculate_fraud_score(self, transaction: Dict[str, Any]) -> float:
        """Calculate fraud risk score using multiple factors"""
        score = 0.0
        
        try:
            # Amount-based scoring
            amount = float(transaction.get('amount', 0))
            if amount > 5000:
                score += 0.3
            elif amount > 1000:
                score += 0.1
            
            # Time-based scoring (unusual hours)
            if 'timestamp' in transaction:
                try:
                    tx_time = datetime.fromisoformat(transaction['timestamp'].replace('Z', '+00:00'))
                    hour = tx_time.hour
                    if hour < 6 or hour > 22:  # Late night/early morning
                        score += 0.2
                except:
                    score += 0.1  # Invalid timestamp format
            
            # Velocity check (simulated - in production, query historical data)
            customer_id = transaction.get('customer_id')
            if customer_id:
                # Simulate velocity check
                velocity_score = self._simulate_velocity_check(customer_id, amount)
                score += velocity_score
            
            # Geographic risk (simulated)
            if 'merchant_country' in transaction:
                high_risk_countries = ['XX', 'YY', 'ZZ']  # Example high-risk countries
                if transaction['merchant_country'] in high_risk_countries:
                    score += 0.4
            
            # Round number bias (amounts ending in 00)
            if amount % 100 == 0 and amount >= 1000:
                score += 0.1
            
            # Ensure score is between 0 and 1
            score = min(max(score, 0.0), 1.0)
            
        except Exception as e:
            logger.warning(f"Error calculating fraud score: {str(e)}")
            score = 0.5  # Default moderate risk
        
        return round(score, 3)
    
    def _simulate_velocity_check(self, customer_id: str, amount: float) -> float:
        """Simulate velocity check (in production, query actual transaction history)"""
        # This is a simulation - in production, query Cosmos DB or cache
        # for recent transactions by this customer
        
        # Generate a pseudo-random velocity score based on customer ID
        hash_value = int(hashlib.md5(customer_id.encode()).hexdigest()[:8], 16)
        velocity_factor = (hash_value % 100) / 100.0
        
        # Higher amounts get higher velocity scores
        amount_factor = min(amount / 10000.0, 0.3)
        
        return velocity_factor * 0.3 + amount_factor
    
    def _enrich_transaction(self, transaction: Dict[str, Any]) -> Dict[str, Any]:
        """Enrich transaction with additional metadata and computed fields"""
        enriched = transaction.copy()
        
        # Add transaction hash for deduplication
        tx_string = f"{transaction.get('customer_id', '')}{transaction.get('merchant_id', '')}{transaction.get('amount', '')}{transaction.get('timestamp', '')}"
        enriched['transaction_hash'] = hashlib.sha256(tx_string.encode()).hexdigest()
        
        # Add processing metadata
        enriched['processor_version'] = '1.0.0'
        enriched['processing_region'] = 'eastus'  # Could be dynamic
        
        # Categorize transaction
        enriched['category'] = self._categorize_transaction(transaction)
        
        # Add risk level
        fraud_score = enriched.get('fraud_score', 0)
        if fraud_score >= 0.8:
            enriched['risk_level'] = 'HIGH'
        elif fraud_score >= 0.5:
            enriched['risk_level'] = 'MEDIUM'
        else:
            enriched['risk_level'] = 'LOW'
        
        return enriched
    
    def _categorize_transaction(self, transaction: Dict[str, Any]) -> str:
        """Categorize transaction based on merchant or amount patterns"""
        merchant_id = transaction.get('merchant_id', '').lower()
        amount = float(transaction.get('amount', 0))
        
        # Simple categorization logic
        if 'grocery' in merchant_id or 'food' in merchant_id:
            return 'FOOD_GROCERY'
        elif 'gas' in merchant_id or 'fuel' in merchant_id:
            return 'FUEL'
        elif 'atm' in merchant_id:
            return 'ATM_WITHDRAWAL'
        elif amount < 50:
            return 'SMALL_PURCHASE'
        elif amount > 1000:
            return 'LARGE_PURCHASE'
        else:
            return 'GENERAL'
    
    def _determine_status(self, transaction: Dict[str, Any]) -> str:
        """Determine final transaction status"""
        validation = transaction.get('validation', {})
        fraud_score = transaction.get('fraud_score', 0)
        
        if not validation.get('is_valid', True):
            return 'REJECTED'
        elif fraud_score > 0.8:
            return 'BLOCKED'
        elif fraud_score > 0.5:
            return 'REVIEW'
        else:
            return 'APPROVED'


def main(eventHubMessages: List[func.EventHubEvent], 
         cosmosOutput: func.Out[func.DocumentList],
         fraudAlertOutput: func.Out[str]) -> None:
    """
    Main Azure Function entry point
    
    Args:
        eventHubMessages: List of Event Hub messages containing transaction data
        cosmosOutput: Cosmos DB output binding for processed transactions
        fraudAlertOutput: Event Hub output binding for fraud alerts
    """
    
    logger.info(f"Processing {len(eventHubMessages)} transaction messages")
    
    processor = TransactionProcessor()
    processed_transactions = []
    fraud_alerts = []
    
    for message in eventHubMessages:
        try:
            # Parse message body
            message_body = message.get_body().decode('utf-8')
            transaction_data = json.loads(message_body)
            
            logger.info(f"Processing transaction: {transaction_data.get('transaction_id', 'unknown')}")
            
            # Process the transaction
            processed_transaction = processor.process_transaction(transaction_data)
            processed_transactions.append(processed_transaction)
            
            # Generate fraud alert if needed
            if processed_transaction.get('is_suspicious', False):
                fraud_alert = {
                    'alert_id': str(uuid.uuid4()),
                    'transaction_id': processed_transaction.get('transaction_id'),
                    'customer_id': processed_transaction.get('customer_id'),
                    'fraud_score': processed_transaction.get('fraud_score'),
                    'risk_level': processed_transaction.get('risk_level'),
                    'amount': processed_transaction.get('amount'),
                    'currency': processed_transaction.get('currency'),
                    'merchant_id': processed_transaction.get('merchant_id'),
                    'alert_timestamp': datetime.now(timezone.utc).isoformat(),
                    'alert_type': 'FRAUD_DETECTION',
                    'status': 'ACTIVE'
                }
                fraud_alerts.append(fraud_alert)
                
                logger.warning(f"Fraud alert generated for transaction {processed_transaction.get('transaction_id')}")
        
        except Exception as e:
            logger.error(f"Error processing message: {str(e)}")
            # Create error record
            error_transaction = {
                'transaction_id': str(uuid.uuid4()),
                'error': str(e),
                'status': 'ERROR',
                'processed_at': datetime.now(timezone.utc).isoformat(),
                'raw_message': message_body if 'message_body' in locals() else 'Unable to parse'
            }
            processed_transactions.append(error_transaction)
    
    # Output processed transactions to Cosmos DB
    if processed_transactions:
        cosmos_documents = []
        for tx in processed_transactions:
            # Ensure required Cosmos DB fields
            tx['id'] = tx.get('transaction_id', str(uuid.uuid4()))
            tx['_ts'] = int(datetime.now(timezone.utc).timestamp())
            cosmos_documents.append(func.Document.from_dict(tx))
        
        cosmosOutput.set(cosmos_documents)
        logger.info(f"Stored {len(cosmos_documents)} transactions in Cosmos DB")
    
    # Output fraud alerts to Event Hub
    if fraud_alerts:
        # Send all alerts as a single message (could be optimized to send individually)
        fraud_alert_message = json.dumps({
            'alerts': fraud_alerts,
            'alert_batch_id': str(uuid.uuid4()),
            'batch_timestamp': datetime.now(timezone.utc).isoformat(),
            'alert_count': len(fraud_alerts)
        })
        fraudAlertOutput.set(fraud_alert_message)
        logger.info(f"Sent {len(fraud_alerts)} fraud alerts to Event Hub")
    
    logger.info(f"Transaction processing completed. Processed: {len(processed_transactions)}, Alerts: {len(fraud_alerts)}")
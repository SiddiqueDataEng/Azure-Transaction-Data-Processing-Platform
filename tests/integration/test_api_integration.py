"""
Integration tests for the Fraud Detection API
"""

import pytest
import requests
import json
import time
from datetime import datetime, timezone
import os
from typing import Dict, Any


class TestFraudDetectionAPIIntegration:
    """Integration tests for the Fraud Detection API"""
    
    @pytest.fixture(scope="class")
    def api_config(self):
        """API configuration for tests"""
        return {
            'base_url': os.getenv('API_BASE_URL', 'http://localhost:8000'),
            'api_token': os.getenv('API_TOKEN', 'demo-token'),
            'timeout': 30
        }
    
    @pytest.fixture
    def api_headers(self, api_config):
        """Standard headers for API requests"""
        return {
            'Authorization': f"Bearer {api_config['api_token']}",
            'Content-Type': 'application/json'
        }
    
    @pytest.fixture
    def sample_transaction(self):
        """Sample transaction data for testing"""
        return {
            'transaction_id': f'test_tx_{int(time.time())}',
            'customer_id': 'test_cust_001',
            'merchant_id': 'test_merch_001',
            'amount': 150.75,
            'currency': 'USD',
            'timestamp': datetime.now(timezone.utc).isoformat(),
            'category': 'FOOD_GROCERY'
        }
    
    @pytest.fixture
    def high_risk_transaction(self):
        """High-risk transaction for testing fraud detection"""
        return {
            'transaction_id': f'test_tx_high_risk_{int(time.time())}',
            'customer_id': 'test_cust_002',
            'merchant_id': 'test_merch_002',
            'amount': 9999.99,  # Large amount
            'currency': 'USD',
            'timestamp': '2024-01-15T03:00:00Z',  # Night transaction
            'category': 'LARGE_PURCHASE'
        }
    
    def test_api_health_check(self, api_config, api_headers):
        """Test API health check endpoint"""
        response = requests.get(
            f"{api_config['base_url']}/health",
            headers=api_headers,
            timeout=api_config['timeout']
        )
        
        assert response.status_code == 200
        
        health_data = response.json()
        assert 'status' in health_data
        assert 'timestamp' in health_data
        assert 'model_loaded' in health_data
        assert health_data['status'] == 'healthy'
    
    def test_root_endpoint(self, api_config):
        """Test root endpoint (no auth required)"""
        response = requests.get(
            f"{api_config['base_url']}/",
            timeout=api_config['timeout']
        )
        
        assert response.status_code == 200
        
        root_data = response.json()
        assert 'service' in root_data
        assert 'version' in root_data
        assert 'status' in root_data
        assert root_data['status'] == 'running'
    
    def test_single_transaction_scoring(self, api_config, api_headers, sample_transaction):
        """Test single transaction fraud scoring"""
        response = requests.post(
            f"{api_config['base_url']}/fraud/score",
            headers=api_headers,
            json=sample_transaction,
            timeout=api_config['timeout']
        )
        
        assert response.status_code == 200
        
        fraud_result = response.json()
        
        # Validate response structure
        required_fields = [
            'transaction_id', 'fraud_score', 'risk_category', 
            'is_suspicious', 'model_version', 'scored_at', 'details'
        ]
        for field in required_fields:
            assert field in fraud_result
        
        # Validate data types and ranges
        assert fraud_result['transaction_id'] == sample_transaction['transaction_id']
        assert 0 <= fraud_result['fraud_score'] <= 1
        assert fraud_result['risk_category'] in ['LOW', 'MEDIUM', 'HIGH']
        assert isinstance(fraud_result['is_suspicious'], bool)
        assert isinstance(fraud_result['details'], dict)
        
        # Validate details
        assert 'processing_time_ms' in fraud_result['details']
        assert fraud_result['details']['processing_time_ms'] > 0
    
    def test_high_risk_transaction_scoring(self, api_config, api_headers, high_risk_transaction):
        """Test high-risk transaction scoring"""
        response = requests.post(
            f"{api_config['base_url']}/fraud/score",
            headers=api_headers,
            json=high_risk_transaction,
            timeout=api_config['timeout']
        )
        
        assert response.status_code == 200
        
        fraud_result = response.json()
        
        # High-risk transaction should have higher fraud score
        # Note: This depends on the model, so we use a reasonable threshold
        assert fraud_result['fraud_score'] >= 0.3  # Should be at least medium risk
        
        # Large amount + night time should trigger higher risk
        if fraud_result['fraud_score'] > 0.7:
            assert fraud_result['risk_category'] == 'HIGH'
            assert fraud_result['is_suspicious'] == True
    
    def test_batch_transaction_scoring(self, api_config, api_headers, sample_transaction, high_risk_transaction):
        """Test batch transaction scoring"""
        batch_request = {
            'transactions': [sample_transaction, high_risk_transaction]
        }
        
        response = requests.post(
            f"{api_config['base_url']}/fraud/score/batch",
            headers=api_headers,
            json=batch_request,
            timeout=api_config['timeout']
        )
        
        assert response.status_code == 200
        
        batch_result = response.json()
        
        # Validate batch response structure
        assert 'results' in batch_result
        assert 'batch_id' in batch_result
        assert 'processed_count' in batch_result
        assert 'processing_time_ms' in batch_result
        
        # Validate batch processing
        assert len(batch_result['results']) == 2
        assert batch_result['processed_count'] == 2
        assert batch_result['processing_time_ms'] > 0
        
        # Validate individual results
        for result in batch_result['results']:
            assert 'transaction_id' in result
            assert 'fraud_score' in result
            assert 0 <= result['fraud_score'] <= 1
            assert result['risk_category'] in ['LOW', 'MEDIUM', 'HIGH']
    
    def test_model_metrics_endpoint(self, api_config, api_headers):
        """Test model metrics endpoint"""
        response = requests.get(
            f"{api_config['base_url']}/model/metrics",
            headers=api_headers,
            timeout=api_config['timeout']
        )
        
        assert response.status_code == 200
        
        metrics = response.json()
        
        # Validate metrics structure
        required_fields = ['model_version', 'feature_count', 'feature_importance']
        for field in required_fields:
            assert field in metrics
        
        # Validate data types
        assert isinstance(metrics['model_version'], str)
        assert isinstance(metrics['feature_count'], int)
        assert isinstance(metrics['feature_importance'], dict)
        assert metrics['feature_count'] > 0
    
    def test_model_retrain_endpoint(self, api_config, api_headers):
        """Test model retraining endpoint"""
        response = requests.post(
            f"{api_config['base_url']}/model/retrain",
            headers=api_headers,
            timeout=api_config['timeout']
        )
        
        assert response.status_code == 200
        
        retrain_result = response.json()
        assert 'message' in retrain_result
        assert 'timestamp' in retrain_result
        assert 'retraining initiated' in retrain_result['message'].lower()
    
    def test_invalid_authentication(self, api_config, sample_transaction):
        """Test API with invalid authentication"""
        invalid_headers = {
            'Authorization': 'Bearer invalid-token',
            'Content-Type': 'application/json'
        }
        
        response = requests.post(
            f"{api_config['base_url']}/fraud/score",
            headers=invalid_headers,
            json=sample_transaction,
            timeout=api_config['timeout']
        )
        
        assert response.status_code == 401
    
    def test_missing_authentication(self, api_config, sample_transaction):
        """Test API without authentication"""
        headers = {'Content-Type': 'application/json'}
        
        response = requests.post(
            f"{api_config['base_url']}/fraud/score",
            headers=headers,
            json=sample_transaction,
            timeout=api_config['timeout']
        )
        
        assert response.status_code == 403  # FastAPI returns 403 for missing auth
    
    def test_invalid_transaction_data(self, api_config, api_headers):
        """Test API with invalid transaction data"""
        invalid_transaction = {
            'transaction_id': 'test_invalid',
            'customer_id': 'test_cust',
            'merchant_id': 'test_merch',
            'amount': -100.0,  # Invalid negative amount
            'currency': 'USD',
            'timestamp': 'invalid-timestamp',  # Invalid timestamp
        }
        
        response = requests.post(
            f"{api_config['base_url']}/fraud/score",
            headers=api_headers,
            json=invalid_transaction,
            timeout=api_config['timeout']
        )
        
        assert response.status_code == 422  # Validation error
    
    def test_missing_required_fields(self, api_config, api_headers):
        """Test API with missing required fields"""
        incomplete_transaction = {
            'transaction_id': 'test_incomplete',
            'amount': 100.0
            # Missing required fields
        }
        
        response = requests.post(
            f"{api_config['base_url']}/fraud/score",
            headers=api_headers,
            json=incomplete_transaction,
            timeout=api_config['timeout']
        )
        
        assert response.status_code == 422  # Validation error
    
    def test_large_batch_request(self, api_config, api_headers):
        """Test API with large batch request (at limit)"""
        # Create 100 transactions (API limit)
        transactions = []
        for i in range(100):
            transactions.append({
                'transaction_id': f'test_batch_tx_{i}',
                'customer_id': f'test_cust_{i % 10}',  # 10 different customers
                'merchant_id': f'test_merch_{i % 5}',  # 5 different merchants
                'amount': 50.0 + (i * 10),
                'currency': 'USD',
                'timestamp': datetime.now(timezone.utc).isoformat(),
                'category': 'GENERAL'
            })
        
        batch_request = {'transactions': transactions}
        
        response = requests.post(
            f"{api_config['base_url']}/fraud/score/batch",
            headers=api_headers,
            json=batch_request,
            timeout=api_config['timeout']
        )
        
        assert response.status_code == 200
        
        batch_result = response.json()
        assert batch_result['processed_count'] == 100
        assert len(batch_result['results']) == 100
    
    def test_oversized_batch_request(self, api_config, api_headers):
        """Test API with oversized batch request (over limit)"""
        # Create 101 transactions (over API limit of 100)
        transactions = []
        for i in range(101):
            transactions.append({
                'transaction_id': f'test_oversized_tx_{i}',
                'customer_id': 'test_cust',
                'merchant_id': 'test_merch',
                'amount': 100.0,
                'currency': 'USD',
                'timestamp': datetime.now(timezone.utc).isoformat(),
                'category': 'GENERAL'
            })
        
        batch_request = {'transactions': transactions}
        
        response = requests.post(
            f"{api_config['base_url']}/fraud/score/batch",
            headers=api_headers,
            json=batch_request,
            timeout=api_config['timeout']
        )
        
        assert response.status_code == 422  # Validation error for too many items
    
    def test_api_response_time(self, api_config, api_headers, sample_transaction):
        """Test API response time performance"""
        start_time = time.time()
        
        response = requests.post(
            f"{api_config['base_url']}/fraud/score",
            headers=api_headers,
            json=sample_transaction,
            timeout=api_config['timeout']
        )
        
        end_time = time.time()
        response_time = (end_time - start_time) * 1000  # Convert to milliseconds
        
        assert response.status_code == 200
        
        # API should respond within reasonable time (adjust threshold as needed)
        assert response_time < 5000  # 5 seconds max
        
        # Check internal processing time
        fraud_result = response.json()
        internal_time = fraud_result['details']['processing_time_ms']
        assert internal_time < response_time  # Internal time should be less than total
    
    def test_concurrent_requests(self, api_config, api_headers, sample_transaction):
        """Test API with concurrent requests"""
        import concurrent.futures
        import threading
        
        def make_request():
            # Create unique transaction for each request
            unique_transaction = sample_transaction.copy()
            unique_transaction['transaction_id'] = f"concurrent_{threading.current_thread().ident}_{int(time.time())}"
            
            response = requests.post(
                f"{api_config['base_url']}/fraud/score",
                headers=api_headers,
                json=unique_transaction,
                timeout=api_config['timeout']
            )
            return response.status_code == 200
        
        # Make 10 concurrent requests
        with concurrent.futures.ThreadPoolExecutor(max_workers=10) as executor:
            futures = [executor.submit(make_request) for _ in range(10)]
            results = [future.result() for future in concurrent.futures.as_completed(futures)]
        
        # All requests should succeed
        assert all(results)
    
    def test_api_error_handling(self, api_config, api_headers):
        """Test API error handling with malformed JSON"""
        response = requests.post(
            f"{api_config['base_url']}/fraud/score",
            headers=api_headers,
            data="invalid json",  # Send invalid JSON
            timeout=api_config['timeout']
        )
        
        assert response.status_code == 422  # Unprocessable Entity
    
    def test_cors_headers(self, api_config):
        """Test CORS headers are present"""
        response = requests.options(
            f"{api_config['base_url']}/fraud/score",
            timeout=api_config['timeout']
        )
        
        # Should have CORS headers
        assert 'access-control-allow-origin' in response.headers
        assert 'access-control-allow-methods' in response.headers


class TestAPIPerformance:
    """Performance tests for the API"""
    
    @pytest.fixture(scope="class")
    def api_config(self):
        """API configuration for performance tests"""
        return {
            'base_url': os.getenv('API_BASE_URL', 'http://localhost:8000'),
            'api_token': os.getenv('API_TOKEN', 'demo-token'),
            'timeout': 60  # Longer timeout for performance tests
        }
    
    @pytest.fixture
    def api_headers(self, api_config):
        """Standard headers for API requests"""
        return {
            'Authorization': f"Bearer {api_config['api_token']}",
            'Content-Type': 'application/json'
        }
    
    def test_throughput_single_requests(self, api_config, api_headers):
        """Test API throughput with single requests"""
        num_requests = 50
        start_time = time.time()
        
        successful_requests = 0
        
        for i in range(num_requests):
            transaction = {
                'transaction_id': f'perf_test_tx_{i}',
                'customer_id': f'perf_cust_{i % 10}',
                'merchant_id': f'perf_merch_{i % 5}',
                'amount': 100.0 + i,
                'currency': 'USD',
                'timestamp': datetime.now(timezone.utc).isoformat(),
                'category': 'GENERAL'
            }
            
            try:
                response = requests.post(
                    f"{api_config['base_url']}/fraud/score",
                    headers=api_headers,
                    json=transaction,
                    timeout=10
                )
                if response.status_code == 200:
                    successful_requests += 1
            except requests.RequestException:
                pass  # Count as failed request
        
        end_time = time.time()
        total_time = end_time - start_time
        
        # Calculate throughput
        throughput = successful_requests / total_time
        
        print(f"Throughput: {throughput:.2f} requests/second")
        print(f"Success rate: {successful_requests}/{num_requests} ({successful_requests/num_requests*100:.1f}%)")
        
        # Assert reasonable performance (adjust thresholds as needed)
        assert successful_requests >= num_requests * 0.95  # 95% success rate
        assert throughput >= 5  # At least 5 requests per second
    
    def test_batch_processing_performance(self, api_config, api_headers):
        """Test batch processing performance"""
        batch_sizes = [10, 25, 50, 100]
        
        for batch_size in batch_sizes:
            transactions = []
            for i in range(batch_size):
                transactions.append({
                    'transaction_id': f'batch_perf_tx_{i}',
                    'customer_id': f'batch_cust_{i % 10}',
                    'merchant_id': f'batch_merch_{i % 5}',
                    'amount': 100.0 + i,
                    'currency': 'USD',
                    'timestamp': datetime.now(timezone.utc).isoformat(),
                    'category': 'GENERAL'
                })
            
            batch_request = {'transactions': transactions}
            
            start_time = time.time()
            
            response = requests.post(
                f"{api_config['base_url']}/fraud/score/batch",
                headers=api_headers,
                json=batch_request,
                timeout=api_config['timeout']
            )
            
            end_time = time.time()
            
            assert response.status_code == 200
            
            batch_result = response.json()
            processing_time = (end_time - start_time) * 1000  # ms
            
            throughput = batch_size / (processing_time / 1000)  # transactions per second
            
            print(f"Batch size {batch_size}: {throughput:.2f} transactions/second")
            
            # Batch processing should be more efficient than individual requests
            assert throughput >= 10  # At least 10 transactions per second in batch


if __name__ == "__main__":
    # Run integration tests
    pytest.main([__file__, "-v", "-s"])
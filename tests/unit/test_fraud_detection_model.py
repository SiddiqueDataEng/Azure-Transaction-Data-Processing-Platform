"""
Unit tests for the fraud detection model
"""

import pytest
import pandas as pd
import numpy as np
from datetime import datetime, timezone
import tempfile
import os
from unittest.mock import patch, MagicMock

# Import the module to test
import sys
sys.path.append(os.path.join(os.path.dirname(__file__), '..', '..', 'src'))
from ml_models.fraud_detection_model import FraudDetectionModel, generate_synthetic_training_data


class TestFraudDetectionModel:
    """Test cases for FraudDetectionModel class"""
    
    @pytest.fixture
    def model(self):
        """Create a fresh model instance for each test"""
        return FraudDetectionModel(model_version="test-1.0.0")
    
    @pytest.fixture
    def sample_transaction_data(self):
        """Create sample transaction data for testing"""
        return pd.DataFrame({
            'transaction_id': ['tx_001', 'tx_002', 'tx_003'],
            'customer_id': ['cust_001', 'cust_002', 'cust_003'],
            'merchant_id': ['merch_001', 'merch_002', 'merch_003'],
            'amount': [100.0, 2500.0, 50.0],
            'currency': ['USD', 'USD', 'EUR'],
            'timestamp': [
                '2024-01-15T10:30:00Z',
                '2024-01-15T02:15:00Z',  # Night transaction
                '2024-01-15T14:45:00Z'
            ],
            'category': ['FOOD_GROCERY', 'LARGE_PURCHASE', 'GENERAL']
        })
    
    @pytest.fixture
    def training_data_with_labels(self):
        """Create training data with fraud labels"""
        data = generate_synthetic_training_data(100)
        return data
    
    def test_model_initialization(self, model):
        """Test model initialization"""
        assert model.model_version == "test-1.0.0"
        assert model.random_forest is None
        assert model.isolation_forest is None
        assert not model.is_trained
        assert len(model.feature_columns) == 0
        assert len(model.label_encoders) == 0
    
    def test_prepare_features_basic(self, model, sample_transaction_data):
        """Test basic feature preparation"""
        features = model.prepare_features(sample_transaction_data)
        
        # Check that features DataFrame is returned
        assert isinstance(features, pd.DataFrame)
        assert len(features) == len(sample_transaction_data)
        
        # Check that time-based features are created
        expected_time_features = ['hour', 'day_of_week', 'is_weekend', 'is_night']
        for feature in expected_time_features:
            assert feature in features.columns
        
        # Check that amount-based features are created
        expected_amount_features = ['amount', 'amount_log', 'amount_rounded', 'amount_percentile']
        for feature in expected_amount_features:
            assert feature in features.columns
    
    def test_prepare_features_time_extraction(self, model, sample_transaction_data):
        """Test time-based feature extraction"""
        features = model.prepare_features(sample_transaction_data)
        
        # Check night transaction detection (02:15 should be night)
        night_transactions = features['is_night']
        assert night_transactions.iloc[1] == 1  # 02:15 is night
        assert night_transactions.iloc[0] == 0  # 10:30 is not night
        assert night_transactions.iloc[2] == 0  # 14:45 is not night
    
    def test_prepare_features_amount_processing(self, model, sample_transaction_data):
        """Test amount-based feature processing"""
        features = model.prepare_features(sample_transaction_data)
        
        # Check log transformation
        assert features['amount_log'].iloc[0] == np.log1p(100.0)
        assert features['amount_log'].iloc[1] == np.log1p(2500.0)
        
        # Check rounded amount detection
        assert features['amount_rounded'].iloc[0] == 1  # 100.0 is rounded
        assert features['amount_rounded'].iloc[2] == 0  # 50.0 is not rounded to 100
    
    def test_prepare_features_categorical_encoding(self, model, sample_transaction_data):
        """Test categorical feature encoding"""
        features = model.prepare_features(sample_transaction_data)
        
        # Check that encoded features are created
        assert 'currency_encoded' in features.columns
        assert 'category_encoded' in features.columns
        
        # Check that encoders are stored
        assert 'currency' in model.label_encoders
        assert 'category' in model.label_encoders
    
    def test_train_supervised(self, model, training_data_with_labels):
        """Test supervised model training"""
        results = model.train(training_data_with_labels, target_column='is_fraud')
        
        # Check training results
        assert isinstance(results, dict)
        assert 'model_version' in results
        assert 'training_timestamp' in results
        assert 'random_forest_auc' in results
        assert 'feature_importance' in results
        
        # Check that models are trained
        assert model.is_trained
        assert model.random_forest is not None
        assert model.isolation_forest is not None
        
        # Check AUC score is reasonable
        assert 0.5 <= results['random_forest_auc'] <= 1.0
    
    def test_train_unsupervised(self, model, sample_transaction_data):
        """Test unsupervised model training (no labels)"""
        results = model.train(sample_transaction_data)  # No target column
        
        # Check training results
        assert isinstance(results, dict)
        assert results['model_type'] == 'unsupervised_only'
        
        # Check that only isolation forest is trained
        assert model.is_trained
        assert model.random_forest is None
        assert model.isolation_forest is not None
    
    def test_predict_before_training(self, model, sample_transaction_data):
        """Test prediction before training raises error"""
        with pytest.raises(ValueError, match="Model must be trained"):
            model.predict(sample_transaction_data)
    
    def test_predict_after_training(self, model, training_data_with_labels, sample_transaction_data):
        """Test prediction after training"""
        # Train the model
        model.train(training_data_with_labels, target_column='is_fraud')
        
        # Make predictions
        predictions = model.predict(sample_transaction_data)
        
        # Check prediction results
        assert isinstance(predictions, pd.DataFrame)
        assert len(predictions) == len(sample_transaction_data)
        
        # Check that fraud scores are present
        assert 'fraud_score' in predictions.columns
        assert 'risk_category' in predictions.columns
        
        # Check fraud scores are in valid range
        fraud_scores = predictions['fraud_score']
        assert all(0 <= score <= 1 for score in fraud_scores)
        
        # Check risk categories are valid
        valid_categories = ['LOW', 'MEDIUM', 'HIGH']
        risk_categories = predictions['risk_category']
        assert all(cat in valid_categories for cat in risk_categories)
    
    def test_predict_unsupervised_only(self, model, sample_transaction_data):
        """Test prediction with unsupervised model only"""
        # Train unsupervised model
        model.train(sample_transaction_data)
        
        # Make predictions
        predictions = model.predict(sample_transaction_data)
        
        # Check that predictions are made
        assert 'fraud_score' in predictions.columns
        assert 'if_fraud_probability' in predictions.columns
        assert 'rf_fraud_probability' not in predictions.columns  # No RF model
    
    def test_save_and_load_model(self, model, training_data_with_labels):
        """Test model saving and loading"""
        # Train the model
        model.train(training_data_with_labels, target_column='is_fraud')
        
        # Save model to temporary file
        with tempfile.NamedTemporaryFile(delete=False, suffix='.pkl') as tmp_file:
            model_path = tmp_file.name
        
        try:
            # Save model
            model.save_model(model_path)
            assert os.path.exists(model_path)
            
            # Create new model instance and load
            new_model = FraudDetectionModel()
            new_model.load_model(model_path)
            
            # Check that model is loaded correctly
            assert new_model.is_trained
            assert new_model.model_version == model.model_version
            assert len(new_model.feature_columns) == len(model.feature_columns)
            assert new_model.random_forest is not None
            assert new_model.isolation_forest is not None
            
        finally:
            # Clean up
            if os.path.exists(model_path):
                os.unlink(model_path)
    
    def test_save_untrained_model(self, model):
        """Test saving untrained model raises error"""
        with tempfile.NamedTemporaryFile(delete=False, suffix='.pkl') as tmp_file:
            model_path = tmp_file.name
        
        try:
            with pytest.raises(ValueError, match="Model must be trained"):
                model.save_model(model_path)
        finally:
            if os.path.exists(model_path):
                os.unlink(model_path)
    
    def test_load_nonexistent_model(self, model):
        """Test loading non-existent model raises error"""
        with pytest.raises(FileNotFoundError):
            model.load_model("nonexistent_model.pkl")
    
    def test_get_feature_importance(self, model, training_data_with_labels):
        """Test feature importance extraction"""
        # Train supervised model
        model.train(training_data_with_labels, target_column='is_fraud')
        
        # Get feature importance
        importance = model.get_feature_importance()
        
        # Check that importance is returned
        assert isinstance(importance, dict)
        assert len(importance) > 0
        
        # Check that all values are between 0 and 1
        assert all(0 <= val <= 1 for val in importance.values())
        
        # Check that importance sums to approximately 1
        assert abs(sum(importance.values()) - 1.0) < 0.01
    
    def test_get_feature_importance_no_rf(self, model, sample_transaction_data):
        """Test feature importance with no Random Forest model"""
        # Train unsupervised only
        model.train(sample_transaction_data)
        
        # Get feature importance (should be empty)
        importance = model.get_feature_importance()
        assert importance == {}


class TestSyntheticDataGeneration:
    """Test cases for synthetic data generation"""
    
    def test_generate_synthetic_data_basic(self):
        """Test basic synthetic data generation"""
        data = generate_synthetic_training_data(100)
        
        # Check data structure
        assert isinstance(data, pd.DataFrame)
        assert len(data) == 100
        
        # Check required columns
        required_columns = [
            'transaction_id', 'customer_id', 'merchant_id', 
            'amount', 'currency', 'category', 'timestamp', 'is_fraud'
        ]
        for col in required_columns:
            assert col in data.columns
    
    def test_generate_synthetic_data_fraud_rate(self):
        """Test fraud rate in synthetic data"""
        data = generate_synthetic_training_data(1000)
        
        fraud_rate = data['is_fraud'].mean()
        
        # Fraud rate should be reasonable (around 10% but can vary due to conditions)
        assert 0.05 <= fraud_rate <= 0.25
    
    def test_generate_synthetic_data_amounts(self):
        """Test amount distribution in synthetic data"""
        data = generate_synthetic_training_data(1000)
        
        amounts = data['amount']
        
        # Check that amounts are positive
        assert all(amounts > 0)
        
        # Check reasonable range (log-normal distribution)
        assert amounts.min() > 0
        assert amounts.max() < 100000  # Reasonable upper bound
    
    def test_generate_synthetic_data_timestamps(self):
        """Test timestamp generation"""
        data = generate_synthetic_training_data(100)
        
        timestamps = pd.to_datetime(data['timestamp'])
        
        # Check that timestamps are datetime objects
        assert all(isinstance(ts, pd.Timestamp) for ts in timestamps)
        
        # Check that timestamps are within reasonable range (last 30 days)
        now = datetime.now(timezone.utc)
        min_time = now - pd.Timedelta(days=30)
        
        assert all(ts >= min_time for ts in timestamps)
        assert all(ts <= now for ts in timestamps)


class TestModelIntegration:
    """Integration tests for the complete model workflow"""
    
    def test_end_to_end_workflow(self):
        """Test complete end-to-end model workflow"""
        # Generate training data
        training_data = generate_synthetic_training_data(500)
        
        # Initialize and train model
        model = FraudDetectionModel(model_version="integration-test-1.0")
        training_results = model.train(training_data, target_column='is_fraud')
        
        # Verify training
        assert model.is_trained
        assert training_results['random_forest_auc'] > 0.5
        
        # Generate test data
        test_data = generate_synthetic_training_data(50)
        
        # Make predictions
        predictions = model.predict(test_data)
        
        # Verify predictions
        assert len(predictions) == 50
        assert all(0 <= score <= 1 for score in predictions['fraud_score'])
        
        # Test model persistence
        with tempfile.NamedTemporaryFile(delete=False, suffix='.pkl') as tmp_file:
            model_path = tmp_file.name
        
        try:
            # Save and reload model
            model.save_model(model_path)
            
            new_model = FraudDetectionModel()
            new_model.load_model(model_path)
            
            # Make predictions with reloaded model
            new_predictions = new_model.predict(test_data)
            
            # Verify predictions are identical
            pd.testing.assert_frame_equal(
                predictions[['transaction_id', 'fraud_score']], 
                new_predictions[['transaction_id', 'fraud_score']]
            )
            
        finally:
            if os.path.exists(model_path):
                os.unlink(model_path)
    
    def test_model_robustness(self):
        """Test model robustness with edge cases"""
        model = FraudDetectionModel()
        
        # Test with minimal data
        minimal_data = pd.DataFrame({
            'transaction_id': ['tx_001'],
            'customer_id': ['cust_001'],
            'merchant_id': ['merch_001'],
            'amount': [1.0],
            'currency': ['USD'],
            'timestamp': ['2024-01-15T10:30:00Z'],
            'category': ['GENERAL'],
            'is_fraud': [0]
        })
        
        # Should handle minimal data without errors
        training_results = model.train(minimal_data, target_column='is_fraud')
        assert model.is_trained
        
        # Should make predictions on new data
        predictions = model.predict(minimal_data)
        assert len(predictions) == 1
        assert 0 <= predictions['fraud_score'].iloc[0] <= 1


if __name__ == "__main__":
    # Run tests
    pytest.main([__file__, "-v"])
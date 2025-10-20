"""
Azure Transaction Data Processing Platform (ATDPP)
Fraud Detection Machine Learning Model

This module contains the fraud detection model training and inference logic
using Azure Machine Learning and scikit-learn.
"""

import pandas as pd
import numpy as np
from sklearn.ensemble import IsolationForest, RandomForestClassifier
from sklearn.preprocessing import StandardScaler, LabelEncoder
from sklearn.model_selection import train_test_split, cross_val_score
from sklearn.metrics import classification_report, confusion_matrix, roc_auc_score
import joblib
import logging
from datetime import datetime, timezone
from typing import Dict, List, Tuple, Any
import json
import os

# Configure logging
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

class FraudDetectionModel:
    """
    Advanced fraud detection model using ensemble methods and anomaly detection
    """
    
    def __init__(self, model_version: str = "1.0.0"):
        self.model_version = model_version
        self.random_forest = None
        self.isolation_forest = None
        self.scaler = StandardScaler()
        self.label_encoders = {}
        self.feature_columns = []
        self.is_trained = False
        
        # Model hyperparameters
        self.rf_params = {
            'n_estimators': 100,
            'max_depth': 10,
            'min_samples_split': 5,
            'min_samples_leaf': 2,
            'random_state': 42,
            'class_weight': 'balanced'
        }
        
        self.if_params = {
            'contamination': 0.1,
            'random_state': 42,
            'n_estimators': 100
        }
    
    def prepare_features(self, df: pd.DataFrame) -> pd.DataFrame:
        """
        Prepare features for model training and inference
        
        Args:
            df: Raw transaction dataframe
            
        Returns:
            Processed feature dataframe
        """
        logger.info("Preparing features for fraud detection model")
        
        # Create a copy to avoid modifying original data
        features_df = df.copy()
        
        # Convert timestamp to datetime if it's not already
        if 'timestamp' in features_df.columns:
            features_df['timestamp'] = pd.to_datetime(features_df['timestamp'])
            
            # Extract time-based features
            features_df['hour'] = features_df['timestamp'].dt.hour
            features_df['day_of_week'] = features_df['timestamp'].dt.dayofweek
            features_df['is_weekend'] = features_df['day_of_week'].isin([5, 6]).astype(int)
            features_df['is_night'] = ((features_df['hour'] >= 22) | (features_df['hour'] <= 6)).astype(int)
        
        # Amount-based features
        if 'amount' in features_df.columns:
            features_df['amount_log'] = np.log1p(features_df['amount'])
            features_df['amount_rounded'] = (features_df['amount'] % 100 == 0).astype(int)
            
            # Amount percentiles (requires historical data in production)
            features_df['amount_percentile'] = features_df['amount'].rank(pct=True)
        
        # Categorical encoding
        categorical_columns = ['currency', 'category', 'merchant_id']
        for col in categorical_columns:
            if col in features_df.columns:
                if col not in self.label_encoders:
                    self.label_encoders[col] = LabelEncoder()
                    # Fit on training data
                    if not self.is_trained:
                        features_df[f'{col}_encoded'] = self.label_encoders[col].fit_transform(
                            features_df[col].astype(str)
                        )
                    else:
                        # Handle unseen categories during inference
                        try:
                            features_df[f'{col}_encoded'] = self.label_encoders[col].transform(
                                features_df[col].astype(str)
                            )
                        except ValueError:
                            # Assign -1 for unseen categories
                            features_df[f'{col}_encoded'] = -1
                else:
                    try:
                        features_df[f'{col}_encoded'] = self.label_encoders[col].transform(
                            features_df[col].astype(str)
                        )
                    except ValueError:
                        features_df[f'{col}_encoded'] = -1
        
        # Customer behavior features (simulated - in production, use historical aggregations)
        if 'customer_id' in features_df.columns:
            # Simulate customer risk score based on customer ID hash
            features_df['customer_risk_score'] = (
                features_df['customer_id'].astype(str).apply(hash).abs() % 100
            ) / 100.0
        
        # Merchant risk features
        if 'merchant_id' in features_df.columns:
            # Simulate merchant risk score
            features_df['merchant_risk_score'] = (
                features_df['merchant_id'].astype(str).apply(hash).abs() % 100
            ) / 100.0
        
        # Select final feature columns
        feature_columns = [
            'amount', 'amount_log', 'amount_rounded', 'amount_percentile',
            'hour', 'day_of_week', 'is_weekend', 'is_night',
            'customer_risk_score', 'merchant_risk_score'
        ]
        
        # Add encoded categorical features
        for col in categorical_columns:
            if f'{col}_encoded' in features_df.columns:
                feature_columns.append(f'{col}_encoded')
        
        # Filter to existing columns
        feature_columns = [col for col in feature_columns if col in features_df.columns]
        self.feature_columns = feature_columns
        
        logger.info(f"Prepared {len(feature_columns)} features: {feature_columns}")
        
        return features_df[feature_columns].fillna(0)
    
    def train(self, training_data: pd.DataFrame, target_column: str = 'is_fraud') -> Dict[str, Any]:
        """
        Train the fraud detection model
        
        Args:
            training_data: Training dataset with features and labels
            target_column: Name of the target column (fraud labels)
            
        Returns:
            Training metrics and model information
        """
        logger.info("Starting fraud detection model training")
        
        # Prepare features
        X = self.prepare_features(training_data)
        y = training_data[target_column] if target_column in training_data.columns else None
        
        if y is None:
            # If no labels available, use unsupervised learning only
            logger.warning("No fraud labels found, training unsupervised model only")
            return self._train_unsupervised(X)
        
        # Split data
        X_train, X_test, y_train, y_test = train_test_split(
            X, y, test_size=0.2, random_state=42, stratify=y
        )
        
        # Scale features
        X_train_scaled = self.scaler.fit_transform(X_train)
        X_test_scaled = self.scaler.transform(X_test)
        
        # Train Random Forest (supervised)
        logger.info("Training Random Forest classifier")
        self.random_forest = RandomForestClassifier(**self.rf_params)
        self.random_forest.fit(X_train_scaled, y_train)
        
        # Train Isolation Forest (unsupervised)
        logger.info("Training Isolation Forest for anomaly detection")
        self.isolation_forest = IsolationForest(**self.if_params)
        self.isolation_forest.fit(X_train_scaled)
        
        # Evaluate models
        rf_predictions = self.random_forest.predict(X_test_scaled)
        rf_probabilities = self.random_forest.predict_proba(X_test_scaled)[:, 1]
        
        if_predictions = self.isolation_forest.predict(X_test_scaled)
        if_predictions = (if_predictions == -1).astype(int)  # Convert to binary
        
        # Calculate metrics
        rf_auc = roc_auc_score(y_test, rf_probabilities)
        rf_cv_scores = cross_val_score(self.random_forest, X_train_scaled, y_train, cv=5)
        
        # Feature importance
        feature_importance = dict(zip(
            self.feature_columns,
            self.random_forest.feature_importances_
        ))
        
        self.is_trained = True
        
        training_results = {
            'model_version': self.model_version,
            'training_timestamp': datetime.now(timezone.utc).isoformat(),
            'training_samples': len(X_train),
            'test_samples': len(X_test),
            'feature_count': len(self.feature_columns),
            'random_forest_auc': rf_auc,
            'random_forest_cv_mean': rf_cv_scores.mean(),
            'random_forest_cv_std': rf_cv_scores.std(),
            'feature_importance': feature_importance,
            'classification_report': classification_report(y_test, rf_predictions, output_dict=True)
        }
        
        logger.info(f"Model training completed. AUC: {rf_auc:.3f}")
        
        return training_results
    
    def _train_unsupervised(self, X: pd.DataFrame) -> Dict[str, Any]:
        """Train unsupervised anomaly detection model"""
        logger.info("Training unsupervised anomaly detection model")
        
        # Scale features
        X_scaled = self.scaler.fit_transform(X)
        
        # Train Isolation Forest
        self.isolation_forest = IsolationForest(**self.if_params)
        self.isolation_forest.fit(X_scaled)
        
        self.is_trained = True
        
        return {
            'model_version': self.model_version,
            'training_timestamp': datetime.now(timezone.utc).isoformat(),
            'training_samples': len(X),
            'feature_count': len(self.feature_columns),
            'model_type': 'unsupervised_only'
        }
    
    def predict(self, transaction_data: pd.DataFrame) -> pd.DataFrame:
        """
        Predict fraud probability for transactions
        
        Args:
            transaction_data: Transaction data to score
            
        Returns:
            DataFrame with fraud predictions and scores
        """
        if not self.is_trained:
            raise ValueError("Model must be trained before making predictions")
        
        # Prepare features
        X = self.prepare_features(transaction_data)
        X_scaled = self.scaler.transform(X)
        
        results = transaction_data.copy()
        
        # Random Forest predictions (if available)
        if self.random_forest is not None:
            rf_probabilities = self.random_forest.predict_proba(X_scaled)[:, 1]
            rf_predictions = self.random_forest.predict(X_scaled)
            
            results['rf_fraud_probability'] = rf_probabilities
            results['rf_fraud_prediction'] = rf_predictions
        
        # Isolation Forest predictions
        if_scores = self.isolation_forest.decision_function(X_scaled)
        if_predictions = self.isolation_forest.predict(X_scaled)
        
        # Convert isolation forest scores to probabilities (0-1 range)
        if_probabilities = 1 / (1 + np.exp(if_scores))  # Sigmoid transformation
        
        results['if_anomaly_score'] = if_scores
        results['if_fraud_probability'] = if_probabilities
        results['if_fraud_prediction'] = (if_predictions == -1).astype(int)
        
        # Ensemble prediction (if both models available)
        if self.random_forest is not None:
            # Weighted average of probabilities
            ensemble_probability = (
                0.7 * results['rf_fraud_probability'] + 
                0.3 * results['if_fraud_probability']
            )
            results['ensemble_fraud_probability'] = ensemble_probability
            results['ensemble_fraud_prediction'] = (ensemble_probability > 0.5).astype(int)
            
            # Final fraud score
            results['fraud_score'] = ensemble_probability
        else:
            results['fraud_score'] = results['if_fraud_probability']
        
        # Risk categorization
        results['risk_category'] = pd.cut(
            results['fraud_score'],
            bins=[0, 0.3, 0.7, 1.0],
            labels=['LOW', 'MEDIUM', 'HIGH']
        )
        
        logger.info(f"Generated fraud predictions for {len(results)} transactions")
        
        return results
    
    def save_model(self, model_path: str) -> None:
        """Save trained model to disk"""
        if not self.is_trained:
            raise ValueError("Model must be trained before saving")
        
        model_data = {
            'model_version': self.model_version,
            'random_forest': self.random_forest,
            'isolation_forest': self.isolation_forest,
            'scaler': self.scaler,
            'label_encoders': self.label_encoders,
            'feature_columns': self.feature_columns,
            'is_trained': self.is_trained,
            'saved_timestamp': datetime.now(timezone.utc).isoformat()
        }
        
        joblib.dump(model_data, model_path)
        logger.info(f"Model saved to {model_path}")
    
    def load_model(self, model_path: str) -> None:
        """Load trained model from disk"""
        if not os.path.exists(model_path):
            raise FileNotFoundError(f"Model file not found: {model_path}")
        
        model_data = joblib.load(model_path)
        
        self.model_version = model_data['model_version']
        self.random_forest = model_data['random_forest']
        self.isolation_forest = model_data['isolation_forest']
        self.scaler = model_data['scaler']
        self.label_encoders = model_data['label_encoders']
        self.feature_columns = model_data['feature_columns']
        self.is_trained = model_data['is_trained']
        
        logger.info(f"Model loaded from {model_path}")
    
    def get_feature_importance(self) -> Dict[str, float]:
        """Get feature importance from Random Forest model"""
        if self.random_forest is None:
            return {}
        
        return dict(zip(
            self.feature_columns,
            self.random_forest.feature_importances_
        ))


def generate_synthetic_training_data(n_samples: int = 10000) -> pd.DataFrame:
    """
    Generate synthetic transaction data for model training
    
    Args:
        n_samples: Number of samples to generate
        
    Returns:
        Synthetic training dataset with fraud labels
    """
    np.random.seed(42)
    
    # Generate base transaction data
    data = {
        'transaction_id': [f'tx_{i:06d}' for i in range(n_samples)],
        'customer_id': [f'cust_{np.random.randint(1, 1000):04d}' for _ in range(n_samples)],
        'merchant_id': [f'merch_{np.random.randint(1, 500):03d}' for _ in range(n_samples)],
        'amount': np.random.lognormal(mean=3, sigma=1.5, size=n_samples),
        'currency': np.random.choice(['USD', 'EUR', 'GBP'], size=n_samples, p=[0.7, 0.2, 0.1]),
        'category': np.random.choice(
            ['FOOD_GROCERY', 'FUEL', 'ATM_WITHDRAWAL', 'GENERAL', 'LARGE_PURCHASE'],
            size=n_samples,
            p=[0.3, 0.15, 0.1, 0.35, 0.1]
        )
    }
    
    # Generate timestamps
    base_time = datetime.now(timezone.utc)
    data['timestamp'] = [
        base_time - pd.Timedelta(days=np.random.randint(0, 30)) +
        pd.Timedelta(hours=np.random.randint(0, 24)) +
        pd.Timedelta(minutes=np.random.randint(0, 60))
        for _ in range(n_samples)
    ]
    
    df = pd.DataFrame(data)
    
    # Generate fraud labels (10% fraud rate)
    fraud_probability = np.random.random(n_samples)
    
    # Higher fraud probability for certain conditions
    fraud_probability += np.where(df['amount'] > 5000, 0.3, 0)  # Large amounts
    fraud_probability += np.where(df['timestamp'].dt.hour.isin([2, 3, 4]), 0.2, 0)  # Late night
    fraud_probability += np.where(df['currency'] != 'USD', 0.1, 0)  # Foreign currency
    
    df['is_fraud'] = (fraud_probability > 0.85).astype(int)
    
    logger.info(f"Generated {n_samples} synthetic transactions with {df['is_fraud'].sum()} fraud cases")
    
    return df


if __name__ == "__main__":
    # Example usage
    logger.info("Starting fraud detection model training example")
    
    # Generate synthetic training data
    training_data = generate_synthetic_training_data(10000)
    
    # Initialize and train model
    model = FraudDetectionModel()
    training_results = model.train(training_data)
    
    # Print training results
    print(json.dumps(training_results, indent=2, default=str))
    
    # Save model
    model.save_model('fraud_detection_model.pkl')
    
    # Test prediction on new data
    test_data = generate_synthetic_training_data(100)
    predictions = model.predict(test_data)
    
    print(f"\nPrediction results:")
    print(f"High risk transactions: {(predictions['risk_category'] == 'HIGH').sum()}")
    print(f"Medium risk transactions: {(predictions['risk_category'] == 'MEDIUM').sum()}")
    print(f"Low risk transactions: {(predictions['risk_category'] == 'LOW').sum()}")
    
    logger.info("Fraud detection model training example completed")
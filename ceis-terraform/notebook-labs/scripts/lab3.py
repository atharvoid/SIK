import os
import numpy as np
import pandas as pd
import boto3
from sklearn.model_selection import train_test_split
from sklearn.linear_model import LinearRegression
from sklearn.metrics import mean_squared_error
from joblib import dump
print('Training on the SageMaker notebook instance (not a managed training job).')
area = np.arange(500, 2500, 200)
df = pd.DataFrame({'Area': area, 'Price': area * 0.05 + 5})
train, val = train_test_split(df, test_size=0.2, random_state=42)
train[['Price', 'Area']].to_csv('/tmp/ceis/results/lab3-train.csv', index=False, header=False)
val[['Price', 'Area']].to_csv('/tmp/ceis/results/lab3-validation.csv', index=False, header=False)
model = LinearRegression().fit(train[['Area']], train['Price'])
pred = model.predict(val[['Area']])
print('Validation MSE:', mean_squared_error(val['Price'], pred))
print('Coefficient:', model.coef_[0], 'Intercept:', model.intercept_)
print('Predictions:', pred.tolist())
dump(model, '/tmp/ceis/results/lab3-model.joblib')
boto3.client('s3').upload_file('/tmp/ceis/results/lab3-model.joblib', os.environ['CEIS_BUCKET'], 'artifacts/lab3-model.joblib')
print('Model saved to S3 under artifacts/lab3-model.joblib')

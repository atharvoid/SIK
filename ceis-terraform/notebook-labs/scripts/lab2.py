import sys, os
import boto3, numpy, pandas, sklearn, sagemaker
from sklearn.linear_model import LinearRegression
print('SageMaker notebook environment')
print('Python:', sys.version.split()[0])
print('AWS identity:', boto3.client('sts').get_caller_identity()['Arn'])
print('S3 bucket:', os.environ['CEIS_BUCKET'])
print('scikit-learn:', sklearn.__version__)
print('SageMaker SDK:', sagemaker.__version__)
model = LinearRegression().fit([[1], [2], [3]], [2, 4, 6])
print('Linear regression prediction for 4:', model.predict([[4]])[0])

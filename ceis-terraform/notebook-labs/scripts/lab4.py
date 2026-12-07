import os, io
import boto3, pandas as pd, numpy as np, joblib
from sklearn.model_selection import train_test_split
from sklearn.compose import ColumnTransformer
from sklearn.pipeline import Pipeline
from sklearn.impute import SimpleImputer
from sklearn.preprocessing import OneHotEncoder, StandardScaler
bucket=os.environ['CEIS_BUCKET']; s3=boto3.client('s3')
df=pd.DataFrame({'Age':[25,30,np.nan,45,22,35,50,np.nan,28,40], 'MonthlyCharges':[29.85,56.95,53.85,42.30,70.70,np.nan,99.65,89.10,29.75,104.80], 'Tenure':[1,4,8,12,3,6,24,10,2,15], 'Contract':['Month-to-month','One year','Month-to-month','Two year','One year','Month-to-month','Two year','One year','Month-to-month','Two year'], 'Churn':[0,0,1,0,0,1,0,0,1,0]})
s3.put_object(Bucket=bucket, Key='lab4/raw.csv', Body=df.to_csv(index=False).encode())
df=pd.read_csv(s3.get_object(Bucket=bucket, Key='lab4/raw.csv')['Body']).drop_duplicates().copy()
df['EstimatedTotalCharges']=df['Tenure']*df['MonthlyCharges']
df['TenureCategory']=pd.cut(df['Tenure'],bins=[-1,3,12,float('inf')],labels=['new','medium','long']).astype(object)
X=df.drop(columns=['Churn']); y=df['Churn']
Xtrain,Xtest,ytrain,ytest=train_test_split(X,y,test_size=0.2,random_state=42,stratify=y)
num=Xtrain.select_dtypes(include='number').columns.tolist(); cat=Xtrain.select_dtypes(exclude='number').columns.tolist()
pre=ColumnTransformer([('num',Pipeline([('imputer',SimpleImputer(strategy='median')),('scaler',StandardScaler())]),num),('cat',Pipeline([('imputer',SimpleImputer(strategy='most_frequent')),('encoder',OneHotEncoder(handle_unknown='ignore'))]),cat)])
train=pre.fit_transform(Xtrain); test=pre.transform(Xtest)
print('Rows and columns:',df.shape,'Missing values:',df.isna().sum().to_dict())
print('Transformed train shape:',train.shape,'test shape:',test.shape)
b=io.BytesIO(); joblib.dump(pre,b); s3.put_object(Bucket=bucket,Key='lab4/preprocessor.joblib',Body=b.getvalue())
s3.put_object(Bucket=bucket,Key='lab4/engineered.csv',Body=df.to_csv(index=False).encode())
print('S3 objects:',[x['Key'] for x in s3.list_objects_v2(Bucket=bucket,Prefix='lab4/').get('Contents',[])])

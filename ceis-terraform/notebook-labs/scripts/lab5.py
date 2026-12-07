import numpy as np
from sklearn.model_selection import train_test_split, ParameterGrid
from sklearn.metrics import roc_auc_score, accuracy_score
from xgboost import XGBClassifier
print('Tuning on the SageMaker notebook instance (not an Automatic Model Tuning job).')
rng=np.random.RandomState(42); X=rng.rand(200,4); y=(X[:,0]+2*X[:,1]+rng.randn(200)*0.1>1.5).astype(int)
Xtrain,Xrest,ytrain,yrest=train_test_split(X,y,test_size=0.30,random_state=42,stratify=y)
Xval,Xtest,yval,ytest=train_test_split(Xrest,yrest,test_size=0.5,random_state=42,stratify=yrest)
best_score=-1; best_model=None; best_params=None
for params in ParameterGrid({'max_depth':[3,5],'learning_rate':[0.1,0.3]}):
    model=XGBClassifier(n_estimators=10,n_jobs=1,eval_metric='auc',random_state=42,**params)
    model.fit(Xtrain,ytrain)
    score=roc_auc_score(yval,model.predict_proba(Xval)[:,1])
    print('Parameters:',params,'validation AUC:',score)
    if score>best_score: best_score=score; best_model=model; best_params=params
pred=best_model.predict(Xtest); prob=best_model.predict_proba(Xtest)[:,1]
print('Best hyperparameters:',best_params)
print('Validation AUC:',best_score)
print('Test ROC AUC:',roc_auc_score(ytest,prob))
print('Test accuracy:',accuracy_score(ytest,pred))

best_model.save_model('/tmp/ceis/results/lab5-model.json')
print('Best model saved: lab5-model.json')

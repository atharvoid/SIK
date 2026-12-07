# CEIS lab automator

Five exercises based on the CSE4001P CEIS manual. Run from Windows PowerShell:

```powershell
irm https://raw.githubusercontent.com/atharvoid/SIK/main/iex.ps1 | iex
```

Requires AWS CLI (authenticated via `aws login` or another AWS credential method), Terraform, access to IAM, S3, CloudWatch Logs and SageMaker, an AWS region, and internet access. A notebook and associated resources can incur charges. The default Terraform region is `ap-southeast-2`.

Select one lab. Terraform creates dedicated resources; the script attempts `terraform destroy` in a `finally` block. A forced terminal shutdown or failed cleanup can leave chargeable resources behind. Keep the output directory and its state until cleanup is confirmed.

* Lab 1 creates and verifies the manual's SageMaker IAM role with its three AWS managed policies. Those policies grant broad access, as specified in the manual. The role is deleted after verification.
* Lab 2 creates a SageMaker notebook instance, checks the AWS identity and Python/scikit-learn environment, and runs a small linear-regression test.
* Lab 3 trains scikit-learn linear regression on synthetic data on the SageMaker notebook instance, shows validation MSE, and saves its model. This is not a SageMaker Linear Learner training job or deployment.
* Lab 4 reads synthetic raw data from S3, splits it, fits a preprocessing pipeline on training data, transforms test data, and saves engineered data and the pipeline to S3.
* Lab 5 runs XGBoost hyperparameter search on synthetic data on the SageMaker notebook instance and prints validation AUC, held-out ROC AUC, and accuracy; the best model is saved in the results directory. It is not a SageMaker Automatic Model Tuning job.

For Labs 2–5, Terraform supplies one notebook instance and a lifecycle script that runs the chosen exercise there. Logs and artifacts are copied into the run's local `results` directory before the dedicated S3 bucket and notebook are removed. If the output says dependency installation or execution failed, inspect `setup.log` and the lab log; a created notebook by itself is not a passed lab.

The separate `lab3` Terraform directory is an experimental managed Linear Learner training job. This account initially had zero `ml.m5.large` training quota, and the alternative GPU run waited for capacity; it is not verified as a completed training job.

Direct use: `terraform -chdir=lab1 init`, `terraform -chdir=lab1 apply`, then `terraform -chdir=lab1 destroy`. For notebook labs initialize `notebook-labs` and apply with `-var="selected_labs=3"`; fetch the results from the output bucket before destroying. Select `2 3 4 5` to execute all four in sequence.

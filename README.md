1.	Install AWS CLI (if not already installed): https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html 
2.	Configure AWS credentials in terminal: type “aws configure”
3.	Install Terraform (if not already installed): https://developer.hashicorp.com/terraform/tutorials/aws-get-started/install-cli  
4.	Clone git repo: https://github.com/iJegorov/IuCloudComputingProject.git
5.	Navigate to “terraform” folder within cloned repo: Open terminal/PowerShell and cd into the “terraform” folder.
6.	Initialize the project: in command line type “terraform init”
7.	Apply terraform: in command line type “terraform apply”
8.	Check outputs: After apply finishes you should see cloudfront_domain — copy the value (dxxxxxxxx.cloudfront.net).
9.	Open browser → https://<cloudfront_domain>
10.	After project is checked destroy it: in command line type “terraform destroy -auto-approve”

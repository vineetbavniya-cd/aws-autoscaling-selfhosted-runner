#!/bin/bash

echo "# -- Step1" >> ~/debig.txt

# Detect current user
USERCURRENT=$(grep -oE "ec2-user|ubuntu" /etc/passwd | tail -n 1)

# =======================================
# Create systemd service
# =======================================
sudo tee /etc/systemd/system/github-runner.service > /dev/null <<EOF
[Unit]
Description=GitHub Actions Runner
After=network.target

[Service]
Type=simple
User=${USERCURRENT}
ExecStart=/usr/local/bin/register-runner.sh
Restart=no

[Install]
WantedBy=multi-user.target
EOF

echo "# -- Step2" >> ~/debig.txt

# =======================================
# Create the register-runner script
# =======================================
sudo tee /usr/local/bin/register-runner.sh > /dev/null <<'EOF'
#!/bin/bash

# Debug log
logfile=~/debig.txt

echo "# -- Step3" >> $logfile

# =======================================
# GitHub Settings (YOU MUST EDIT)
# =======================================

RUNNER_SCOPE="org"                # repo or org
GITHUB_OWNER="clouddrove-sandbox"    # org or user
GITHUB_REPO=""             # leave empty "" for org-level
GITHUB_PAT="ghp_iXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX" # replace with NEW PAT

# =======================================
# AWS Metadata
# =======================================

TOKEN=$(curl -s -X PUT "http://169.254.169.254/latest/api/token" \
  -H "X-aws-ec2-metadata-token-ttl-seconds: 21600" || true)

echo "TOKEN = ${TOKEN}" >> $logfile

AWS_REGION=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/placement/availability-zone | sed 's/[a-z]$//')

AWS_REGION=${AWS_REGION:-unknown-region}

echo "AWS_REGION = ${AWS_REGION}" >> $logfile


INSTANCE_TYPE=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/instance-type)

echo "INSTANCE_TYPE = ${INSTANCE_TYPE}" >> $logfile

DATE=$(date +%Y-%m-%d_%H-%M)

echo "DATE = ${DATE}" >> $logfile

echo "# Build API URLs-- Step4" >> $logfile


# =======================================
# Build API URLs
# =======================================

if [ "$RUNNER_SCOPE" = "org" ]; then
    echo "[INFO] Using ORGANIZATION runner" | tee -a $logfile

    GITHUB_URL="https://github.com/$GITHUB_OWNER"
    TOKEN_URL="https://api.github.com/orgs/$GITHUB_OWNER/actions/runners/registration-token"
    RUNNER_LIST_URL="https://api.github.com/orgs/$GITHUB_OWNER/actions/runners"
    RUNNER_DELETE_URL="https://api.github.com/orgs/$GITHUB_OWNER/actions/runners"

else
    echo "[INFO] Using REPOSITORY runner" | tee -a $logfile

    GITHUB_URL="https://github.com/$GITHUB_OWNER/$GITHUB_REPO"
    TOKEN_URL="https://api.github.com/repos/$GITHUB_OWNER/$GITHUB_REPO/actions/runners/registration-token"
    RUNNER_LIST_URL="https://api.github.com/repos/$GITHUB_OWNER/$GITHUB_REPO/actions/runners"
    RUNNER_DELETE_URL="https://api.github.com/repos/$GITHUB_OWNER/$GITHUB_REPO/actions/runners"
fi

# =======================================
# Kill offline runners
# =======================================
echo "Kill offline runners -- Step5" >> $logfile

OFFLINE_RUNNERS=$(curl -s \
  -H "Authorization: token $GITHUB_PAT" \
  -H "Accept: application/vnd.github+json" \
  "$RUNNER_LIST_URL" | jq -r '.runners[] | select(.status=="offline") | "\(.id) \(.name)"')

echo "# -- Step6" >> $logfile

sleep 40

if [ -n "$OFFLINE_RUNNERS" ]; then
  echo "$OFFLINE_RUNNERS" | while read -r ID NAME; do
    echo "Deleting offline runner $NAME ($ID)" | tee -a $logfile

    curl -s -X DELETE \
      -H "Authorization: token $GITHUB_PAT" \
      -H "Accept: application/vnd.github+json" \
      "$RUNNER_DELETE_URL/$ID"
  done
else
  echo "[INFO] No offline runners found." | tee -a $logfile
fi

echo "#Labels -- Step12" >> $logfile

# =======================================
# Labels
# =======================================
USERCURRENT=$(grep -oE "ec2-user|ubuntu" /etc/passwd | tail -n 1)
LABELS="aws,$AWS_REGION,$INSTANCE_TYPE,$USERCURRENT"
echo "LABELS => ${LABELS} -- Step12" >> $logfile

echo "#Setup folder -- Step13" >> $logfile

# =======================================
# Setup folder
# =======================================

if [ "${USERCURRENT}" != "ubuntu" ]; then
  sudo yum update -y
  sudo yum install -y libicu
  echo "# -- Step14" >> $logfile
  mkdir -p ~/testing
  cd ~/testing
  echo "# -- Step15" >> $logfile
else 
  mkdir -p ~/testing
  cd ~/testing
  echo "# -- Step14" >> $logfile
fi


echo "#Fetch registration token -- Step15" >> $logfile

# =======================================
# Fetch registration token
# =======================================

GITHUB_TOKEN=$(curl -s -X POST \
  -H "Authorization: token $GITHUB_PAT" \
  -H "Accept: application/vnd.github+json" \
  "$TOKEN_URL" | jq -r .token)

if [[ "$GITHUB_TOKEN" == "null" || -z "$GITHUB_TOKEN" ]]; then
  echo "ERROR: Could not fetch GitHub registration token" | tee -a $logfile
  exit 1
fi

echo "#Download Runner -- Step18" >> $logfile

# =======================================
# Download Runner
# =======================================

ARCH=$(uname -m)
echo "#ARCH => ${ARCH}-- Step18" >> $logfile

if [ "${ARCH}" = "aarch64" ]; then
    if [ ! -f "actions-runner.tar.gz" ]; then
        RUNNER_VERSION=$(curl -s https://api.github.com/repos/actions/runner/releases/latest \
            | jq -r .tag_name)

        curl -L -o actions-runner.tar.gz \
        https://github.com/actions/runner/releases/download/${RUNNER_VERSION}/actions-runner-linux-arm64-${RUNNER_VERSION#v}.tar.gz

        tar xzf ./actions-runner.tar.gz
        echo "#tar ${RUNNER_VERSION} => ${ARCH} arm64 -- Step19" >> $logfile
    fi
else
    if [ ! -f "actions-runner.tar.gz" ];then
        RUNNER_VERSION=$(curl -s https://api.github.com/repos/actions/runner/releases/latest \
        | jq -r .tag_name)

        curl -L -o actions-runner.tar.gz \
        https://github.com/actions/runner/releases/download/${RUNNER_VERSION}/actions-runner-linux-x64-${RUNNER_VERSION#v}.tar.gz
        
        tar xzf ./actions-runner.tar.gz
        echo "#tar ${RUNNER_VERSION} => ${ARCH} amd64 -- Step19" >> $logfile
    fi
fi

echo "# -- Step20" >> $logfile

sudo chown $USERCURRENT:$USERCURRENT ~/testing/*

echo "# -- Step25" >> $logfile

# =======================================
# Configure Runner
# =======================================

if [ ! -f .runner ]; then
  sudo -u $USERCURRENT ./config.sh \
    --url $GITHUB_URL \
    --token $GITHUB_TOKEN \
    --unattended \
    --replace \
    --labels "$LABELS" \
    #--name "aws-github-runner-${DATE}" 

  echo "#config complete  -- Step29" >> $logfile

  sudo ./svc.sh install || true
  sudo ./svc.sh start || true

  echo "#svc start  -> installation -- Step30" >> $logfile
fi

EOF

# END OF register-runner.sh

sudo chmod +x /usr/local/bin/register-runner.sh
echo "# -- Step32" >> ~/debig.txt

# Start the service
sudo systemctl daemon-reload
sudo systemctl start github-runner.service
sudo systemctl enable github-runner.service

echo "# -- Step34" >> ~/debig.txt

echo "Runner installation triggered!"

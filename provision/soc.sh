#!/bin/bash

set -e

##################################################
# Configuration Variables 
##################################################
ELASTIC_PASSWORD="CHANGE_ME"
SHARED_DIR="/vagrant"
IP_ADDR="192.168.56.20"

apt update
apt install -y curl wget apt-transport-https gnupg jq unzip

##################################################
# Setup apt sources
##################################################

curl -fsSL https://artifacts.elastic.co/GPG-KEY-elasticsearch |sudo gpg --dearmor -o /usr/share/keyrings/elastic.gpg
echo "deb [signed-by=/usr/share/keyrings/elastic.gpg] https://artifacts.elastic.co/packages/8.x/apt stable main" > /etc/apt/sources.list.d/elastic-8.x.list
apt update

##################################################
# Install Elasticsearch
##################################################

apt install elasticsearch

##################################################
# Configure Elasticsearch (disabled HTTPS and TLS, reset password  )
##################################################

mkdir -p /var/lib/elasticsearch
mkdir -p /var/log/elasticsearch

chown -R elasticsearch:elasticsearch /var/lib/elasticsearch
chown -R elasticsearch:elasticsearch /var/log/elasticsearch

cat > /etc/elasticsearch/elasticsearch.yml <<EOF
cluster.name: soc-lab
node.name: soc-node1
path.data: /var/lib/elasticsearch
path.logs: /var/log/elasticsearch
network.host: 0.0.0.0
discovery.type: single-node

# --- SECURITY SECTION ---
xpack.security.enabled: true
xpack.security.enrollment.enabled: true

# Disable HTTP SSL (for easy Browser/Kibana access)
xpack.security.http.ssl.enabled: false

# Disable Transport SSL
xpack.security.transport.ssl.enabled: false
EOF

##################################################
# Start Elasticsearch 
##################################################

systemctl daemon-reload
systemctl enable --now elasticsearch

echo "Waiting for Elasticsearch..."

until curl http://localhost:9200 >/dev/null 2>&1
do
 sleep 5
done

##################################################
# Extract elastic password
##################################################

printf "y\n$ELASTIC_PASSWORD\n$ELASTIC_PASSWORD\n" | /usr/share/elasticsearch/bin/elasticsearch-reset-password -u elastic -i -f
echo "elastic password: $ELASTIC_PASSWORD" > ${SHARED_DIR}/elastic_config.txt

KIBANA_PASSWORD=$(/usr/share/elasticsearch/bin/elasticsearch-reset-password -u kibana_system -f -b | grep "New value:" | awk '{print $NF}')
echo "kibana_system password: $KIBANA_PASSWORD" >> ${SHARED_DIR}/elastic_config.txt

chmod 644 $SHARED_DIR/elastic_config.txt

echo "Validating new Elasticsearch password ..."

curl -u elastic:$ELASTIC_PASSWORD http://localhost:9200

ELASTIC_VERSION=$(curl -u elastic:$ELASTIC_PASSWORD http://localhost:9200 | jq -r '.version.number')

echo "[*] Installed Elasticsearch version: $ELASTIC_VERSION"
echo "Elasticsearch version: $ELASTIC_VERSION" >> ${SHARED_DIR}/elastic_config.txt

##################################################
# Install Kibana
##################################################

sudo apt install kibana

cat > /etc/kibana/kibana.yml <<EOF
server.host: "0.0.0.0"
elasticsearch.hosts: ["http://localhost:9200"]
elasticsearch.username: "kibana_system"
elasticsearch.password: "$KIBANA_PASSWORD"
EOF

# For Elastic Defend
/usr/share/kibana/bin/kibana-encryption-keys generate | grep -E '^xpack\..*:' > /tmp/kibana.keys
cat /tmp/kibana.keys >> /etc/kibana/kibana.yml

systemctl daemon-reload
systemctl enable --now kibana

echo "[*] Waiting for Kibana ..."
until [ "$(curl -s -u elastic:$ELASTIC_PASSWORD http://localhost:5601/api/status | jq -r '.status.overall.level' 2>/dev/null)" == "available" ]; do
    echo "    - Still initializing plugins..."
    sleep 10
done

############################################
# INITIALIZE FLEET
############################################
echo "[*] Initializing Fleet..."
curl -s -X POST http://localhost:5601/api/fleet/setup -H "kbn-xsrf: true" -u elastic:$ELASTIC_PASSWORD

echo ""

############################################
# CREATE FLEET-SERVER POLICY
############################################
echo "[*] Creating fleet-server-policy..."
curl -s -u elastic:$ELASTIC_PASSWORD \
  -X POST -H "kbn-xsrf: kibana" -H "Content-type: application/json" \
  "http://localhost:5601/api/fleet/agent_policies" \
  -d '{
    "id": "fleet-server-policy",
    "name": "Fleet-Server-Policy",
    "namespace": "default",
    "monitoring_enabled": []
  }'

echo ""

############################################
# ADD FLEET-SERVER INTEGRATION
############################################
echo "[*] Adding fleet-server integration..."
curl -s -u elastic:$ELASTIC_PASSWORD \
  -X POST -H "kbn-xsrf: kibana" -H "Content-type: application/json" \
  "http://localhost:5601/api/fleet/package_policies" \
  -d '{
    "name": "fleet_server-1",
    "namespace": "default",
    "policy_id": "fleet-server-policy",
    "package": {
      "name": "fleet_server",
      "version": "1.6.0"
    }
  }'


############################################
# CREATE SOC POLICY
############################################
echo "[*] Creating SOC-Lab-Policy..."
SOC_POLICY_ID=$(curl -s -X POST http://localhost:5601/api/fleet/agent_policies \
    -H "kbn-xsrf: true" -H "Content-Type: application/json" -u elastic:$ELASTIC_PASSWORD \
    -d '{"name":"SOC-Lab-Policy","namespace":"default","monitoring_enabled":["logs","metrics"]}' | jq -r '.item.id')

echo "[*] SOC Policy ID: $SOC_POLICY_ID"
echo "SOC Policy ID: $SOC_POLICY_ID" >> ${SHARED_DIR}/elastic_config.txt

############################################
# INSTALL WINDOWS INTEGRATION TO SOC POLICY
############################################

echo "[*] Adding Windows telemetry integration..."

WIN_VERSION=$(curl -s -u elastic:$ELASTIC_PASSWORD "http://localhost:5601/api/fleet/epm/packages/windows" | jq -r '.item.version')

curl -s -X POST http://localhost:5601/api/fleet/package_policies \
  -H "kbn-xsrf: true" -H "Content-Type: application/json" -u elastic:$ELASTIC_PASSWORD \
  -d "{
    \"name\": \"windows-integration\",
    \"namespace\": \"default\",
    \"policy_id\": \"$SOC_POLICY_ID\",
    \"package\": {
      \"name\": \"windows\",
      \"version\": \"$WIN_VERSION\"
    }
  }"

echo ""

############################################
# INSTALL ELASTIC DEFEND INTEGRATION TO SOC POLICY
############################################

echo "[*] Adding Elastic Defend integration..."

ENDPOINT_VERSION=$(curl -s -u elastic:$ELASTIC_PASSWORD \
http://localhost:5601/api/fleet/epm/packages/endpoint \
| jq -r '.item.version')

curl -s -X POST http://localhost:5601/api/fleet/epm/packages/endpoint/$ENDPOINT_VERSION \
-H "kbn-xsrf: true" \
-u elastic:$ELASTIC_PASSWORD

curl -s -X POST http://localhost:5601/api/fleet/package_policies \
  -H "kbn-xsrf: true" \
  -H "Content-Type: application/json" \
  -u elastic:$ELASTIC_PASSWORD \
  -d "{
    \"name\": \"elastic-defend\",
    \"policy_id\": \"$SOC_POLICY_ID\",
    \"package\": {
      \"name\": \"endpoint\",
      \"version\": \"$ENDPOINT_VERSION\"
    },
    \"inputs\": [
      {
        \"type\": \"ENDPOINT_INTEGRATION_CONFIG\",
        \"enabled\": true,
        \"streams\": [],
        \"config\": {
          \"_config\": {
            \"value\": {
              \"type\": \"endpoint\",
              \"endpointConfig\": {
                \"preset\": \"EDRComplete\"
              }
            }
          }
        }
      }
    ]
  }"


############################################
# INSTALL FLEET SERVER
############################################
echo "[*] Installing Fleet Server..."
# Generate service token for the agent
SERVICE_TOKEN=$(curl -s -u elastic:$ELASTIC_PASSWORD -X POST \
    http://localhost:9200/_security/service/elastic/fleet-server/credential/token/fleet-token \
    | jq -r '.token.value')

echo "[*] Service Token: $SERVICE_TOKEN"
echo "Service Token: $SERVICE_TOKEN" >> ${SHARED_DIR}/elastic_config.txt

# Using the Elastic version installed
cd /tmp
wget -q "https://artifacts.elastic.co/downloads/beats/elastic-agent/elastic-agent-${ELASTIC_VERSION}-linux-x86_64.tar.gz" -O elastic-agent.tar.gz
tar -xzf elastic-agent.tar.gz
cd elastic-agent-${ELASTIC_VERSION}-linux-x86_64/

./elastic-agent install \
  --fleet-server-es=http://localhost:9200 \
  --fleet-server-service-token=$SERVICE_TOKEN \
  --fleet-server-policy=fleet-server-policy \
  --fleet-server-port=8220 \
  --insecure --non-interactive

############################################
# CONFIGURE FLEET HOST
############################################

echo "[*] Setting Fleet Server host..."

curl -s -u elastic:$ELASTIC_PASSWORD \
   -X PUT -H "kbn-xsrf: kibana" \
   -H "Content-Type: application/json" \
   "http://localhost:5601/api/fleet/settings" \
   -d "{\"fleet_server_hosts\": [\"https://$IP_ADDR:8220\"]}"

# Add elasticsearch to fleet's default output
curl -X PUT http://localhost:5601/api/fleet/outputs/fleet-default-output \
-u elastic:$ELASTIC_PASSWORD \
-H "kbn-xsrf: true" \
-H "Content-Type: application/json" \
-d "{
  \"name\": \"default\",
  \"type\": \"elasticsearch\",
  \"hosts\": [\"http://$IP_ADDR:9200\"],
  \"is_default\": true,
  \"is_default_monitoring\": true
}"


echo ""

############################################
# WAIT FOR FLEET SERVER
############################################

echo "[*] Waiting for Fleet Server..."

until curl -k https://${IP_ADDR}:8220/api/status >/dev/null 2>&1
do
    sleep 5
done

############################################
# GENERATE ENROLLMENT TOKEN
############################################

echo "[*] Generating enrollment token..."

ENROLL_TOKEN=$(curl -s \
-X POST \
http://localhost:5601/api/fleet/enrollment_api_keys \
-H "kbn-xsrf: true" \
-H "Content-Type: application/json" \
-u elastic:$ELASTIC_PASSWORD \
-d "{
\"policy_id\":\"$SOC_POLICY_ID\"
}" \
| jq -r '.item.api_key')

echo "[*] Enrollment token for windows: $ENROLL_TOKEN" 
echo "Enrollment token for windows: $ENROLL_TOKEN" >> ${SHARED_DIR}/elastic_config.txt

############################################
# INSTALL & ENABLE DETECTION RULES
############################################

echo "[*] Validating detction engine index..."

curl -s -k -u "elastic:$ELASTIC_PASSWORD" -X POST "http://localhost:5601/api/detection_engine/index" -H "kbn-xsrf: true"

echo "[*] Installing prebuilt detection rules..."

curl -s -u "elastic:$ELASTIC_PASSWORD"   -X PUT "http://localhost:5601/api/detection_engine/rules/prepackaged"   -H "kbn-xsrf: true"

echo "[*] Fetching rule IDs..."

curl -s -u "elastic:$ELASTIC_PASSWORD" "http://localhost:5601/api/detection_engine/rules/_find?per_page=10000" -H "kbn-xsrf: true" | jq -r '.data[].id' > /tmp/rule_ids.txt

echo "[*] Enabling rules in batches..."

split -l 100 /tmp/rule_ids.txt /tmp/rules_batch_

for file in /tmp/rules_batch_*; do

  IDS=$(jq -R . "$file" | jq -s .)

  curl -s -u "elastic:$ELASTIC_PASSWORD" \
    -X POST "http://localhost:5601/s/default/api/detection_engine/rules/_bulk_action" \
    -H "kbn-xsrf: true" \
    -H "Content-Type: application/json" \
    -d "{\"action\":\"enable\",\"ids\":$IDS}"

  echo "[+] Enabled batch: $file"

  sleep 1

done

echo "[+] Detection rules installed and enabled"

curl -s -u "elastic:$ELASTIC_PASSWORD" "http://localhost:5601/api/detection_engine/rules/_find?filter=alert.attributes.enabled:true&per_page=1" -H "kbn-xsrf: true" | jq '.total'

############################################
# SUMMARIZE
############################################

echo ""
echo "[+] SOC LAB READY"
echo ""
echo "Kibana:"
echo "http://${IP_ADDR}:5601"
echo ""
echo "username: elastic"
echo "password: ${ELASTIC_PASSWORD}"
echo ""

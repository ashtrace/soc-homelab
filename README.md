# SOC Homelab

This repository contains Vagrant provisioning scripts to automate the setup of
-  a SOC/SIEM lab on Ubuntu hosting
    - Elasticsearch
    - Kibana
    - Kibana fleet for agent enrollment
    - Enabled pre-built rules
- a Microsoft Windows 11 Endpoint
    - Enabled Audit Policies for logging
    - PowerShell Script Block logging and Module Logging
    - Sysmon Monitoring
    - Elastic Agent

## Installation

- Install Virtualbox and Vagrant for your host system.
- Clone this repository and `cd` into it.
- Run the following to setup the SIEM VM
    ```
    vagrant up soc
    ```
- Next, run the following to spawn a pre-configured enpoint for monitoring
    ```
    vagrant up win11
    ```

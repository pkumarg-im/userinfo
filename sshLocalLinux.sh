#!/usr/bin/bash

IP=$(netsh interface ip show config name="Wi-Fi" | grep -oP "IP Address:.* \K\d+\.\d+\.\d+\.\d+")
ssh -b $IP pkumarg@192.168.1.5

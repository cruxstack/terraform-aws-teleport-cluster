#!/bin/bash -xe

# --- script------------------------------------------------

yum install -y binutils
yum install -y kpatch-dnf
yum kernel-livepatch -y auto
yum install -y kpatch-runtime

systemctl enable kpatch.service
systemctl start kpatch.service

# al2023 locks dnf to the ami's release; latest pulls fixes published since
dnf upgrade -y --releasever=latest

#!/bin/bash
# Cleanup script for old GitHub ARC installation

set -e

echo "========================================="
echo "Cleaning up old GitHub ARC installation"
echo "========================================="
echo ""

# Uninstall old Helm release
echo "Uninstalling old Helm release..."
if helm list -n github-arc-system | grep -q github-arc-system; then
    helm uninstall github-arc-system -n github-arc-system
    echo "✓ Helm release uninstalled"
else
    echo "✓ No Helm release found in github-arc-system namespace"
fi

# Delete old namespace
echo ""
echo "Deleting old namespace..."
if oc get namespace github-arc-system &> /dev/null; then
    oc delete namespace github-arc-system
    echo "✓ Namespace github-arc-system deleted"
else
    echo "✓ Namespace github-arc-system does not exist"
fi

# Delete old ClusterRole (created by Helm)
echo ""
echo "Deleting old ClusterRole..."
if oc get clusterrole github-arc-system-gha-rs-controller &> /dev/null; then
    oc delete clusterrole github-arc-system-gha-rs-controller
    echo "✓ ClusterRole github-arc-system-gha-rs-controller deleted"
else
    echo "✓ ClusterRole github-arc-system-gha-rs-controller does not exist"
fi

# Delete old ClusterRoleBinding if it exists
echo ""
echo "Checking for old ClusterRoleBindings..."
if oc get clusterrolebinding github-arc-system-gha-rs-controller &> /dev/null; then
    oc delete clusterrolebinding github-arc-system-gha-rs-controller
    echo "✓ ClusterRoleBinding deleted"
else
    echo "✓ No old ClusterRoleBinding found"
fi

echo ""
echo "========================================="
echo "Cleanup complete!"
echo "========================================="
echo ""
echo "You can now run ./deploy-arc.sh to deploy with IBM namespace conventions"
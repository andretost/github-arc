# GitHub ARC on OpenShift - Deployment Documentation

This repository contains comprehensive documentation for deploying GitHub Action Runner Controller (ARC) on an OpenShift cluster with IBM namespace conventions.

## 📚 Documentation Overview

This deployment guide is based on the Red Hat Developer article: [How to securely deploy GitHub ARC on OpenShift](https://developers.redhat.com/articles/2025/02/17/how-securely-deploy-github-arc-openshift)

### Available Documents

1. **[github-arc-openshift-deployment-guide.md](github-arc-openshift-deployment-guide.md)**
   - Complete deployment guide with all steps
   - Security considerations and best practices
   - Troubleshooting section
   - Reference documentation

2. **[deployment-plan.md](deployment-plan.md)**
   - Detailed phase-by-phase deployment plan
   - Architecture diagrams (Mermaid)
   - Step-by-step commands with explanations
   - Success criteria for each phase
   - Comprehensive troubleshooting guide
   - Maintenance procedures

3. **[quick-start-checklist.md](quick-start-checklist.md)**
   - Quick reference checklist for deployment
   - Track your progress
   - Verification commands
   - Success criteria

## 🎯 What is GitHub ARC?

GitHub Action Runner Controller (ARC) enables you to run GitHub Actions workflows on your own infrastructure. Key benefits:

- **Self-hosted**: Run CI/CD workloads in your own environment
- **Scalable**: Automatically scale runners based on demand
- **Secure**: Control the execution environment and security policies
- **Cost-effective**: Use your existing infrastructure

## 🏗️ Architecture

ARC consists of three main components:

1. **Controller**: Manages the lifecycle of runner resources
2. **Listener**: Receives webhooks from GitHub and queues jobs
3. **Runners**: Ephemeral containers that execute workflow jobs

These components are deployed across two namespaces:
- `ibm-github-arc-system` - Controller and listener(s)
- `ibm-github-arc-runners` - Runner pods (ephemeral)

## 🚀 Quick Start

### Prerequisites

- OpenShift cluster with admin access
- `oc` CLI tool installed
- `helm` CLI tool (version 3.x)
- GitHub Personal Access Token
- GitHub repository or organization URL

### Deployment Steps Summary

1. **Security Setup**
   - Create custom SecurityContextConstraint
   - Define ClusterRole

2. **Deploy ARC System**
   - Install controller and listener via Helm

3. **Deploy Runners**
   - Create security-hardened runner configuration
   - Deploy runner scale set
   - Bind permissions

4. **Test**
   - Create test workflow
   - Verify runner execution

### Environment Variables

```bash
export GITHUB_ARC_SYSTEM_NAMESPACE="ibm-github-arc-system"
export GITHUB_ARC_SYSTEM_INSTALLATION_NAME="github-arc-system"
export GITHUB_ARC_RUNNER_NAMESPACE="ibm-github-arc-runners"
export GITHUB_ARC_RUNNER_INSTALLATION_NAME="github-arc-runners"
export GITHUB_CONFIG_URL="https://github.com/<your_enterprise/org/repo>"
export GITHUB_PAT="<your_github_pat>"
```

## 📋 Deployment Workflow

```mermaid
graph LR
    A[Prerequisites] --> B[Security Setup]
    B --> C[Deploy ARC System]
    C --> D[Deploy Runners]
    D --> E[Configure Permissions]
    E --> F[Test Deployment]
    F --> G[Production Ready]
```

## 🔒 Security Features

This deployment implements several security best practices:

- **Custom SecurityContextConstraint**: Forces specific uid/gid (1001/123)
- **Capability Dropping**: Removes ALL Linux capabilities
- **Non-root Execution**: Ensures containers run as non-root
- **Privilege Escalation Disabled**: Prevents security vulnerabilities
- **RBAC Controls**: Limits permissions via ClusterRole bindings

## 📖 How to Use This Documentation

### For First-Time Deployment

1. Start with **[deployment-plan.md](deployment-plan.md)** to understand the complete process
2. Use **[quick-start-checklist.md](quick-start-checklist.md)** to track your progress
3. Refer to **[github-arc-openshift-deployment-guide.md](github-arc-openshift-deployment-guide.md)** for detailed reference

### For Troubleshooting

1. Check the troubleshooting sections in **deployment-plan.md**
2. Review logs using commands in **quick-start-checklist.md**
3. Consult the detailed guide for specific error scenarios

### For Additional Runner Groups

Follow the "Deploy Additional Runners" section in either:
- **deployment-plan.md** (Phase 10)
- **github-arc-openshift-deployment-guide.md** (Step 9)

## 🔧 Configuration Files Needed

You'll need to create these configuration files during deployment:

1. **github-arc-scc.yaml** - SecurityContextConstraint definition
2. **github-arc-clusterrole.yaml** - ClusterRole definition
3. **values.yaml** - Runner security configuration
4. **test-arc.yml** - Test workflow (in your GitHub repo)

All file contents are provided in the deployment documentation.

## ✅ Success Criteria

Your deployment is successful when:

- ✅ Controller pod is running in `ibm-github-arc-system`
- ✅ Listener pod is running in `ibm-github-arc-system`
- ✅ Test workflow completes successfully
- ✅ Runner pods use the correct SCC (github-arc)
- ✅ Security context shows uid=1001, gid=123
- ✅ No error messages in logs

## 🛠️ Common Commands

```bash
# Check deployment status
oc get pods -n ibm-github-arc-system
oc get pods -n ibm-github-arc-runners

# View logs
oc logs -n ibm-github-arc-system -l app.kubernetes.io/name=gha-rs-controller
oc logs -n ibm-github-arc-system -l app.kubernetes.io/part-of=gha-rs-github-arc-runners

# Check SCC assignment
oc get pod <runner-pod> -n ibm-github-arc-runners -o jsonpath='{.metadata.annotations.openshift\.io/scc}'

# View events
oc get events -n ibm-github-arc-system --sort-by='.lastTimestamp'
oc get events -n ibm-github-arc-runners --sort-by='.lastTimestamp'
```

## 🔄 Maintenance

### Regular Tasks

- **PAT Rotation**: Every 90 days (recommended)
- **Component Updates**: Check for ARC updates monthly
- **Security Audits**: Review SCC and RBAC quarterly
- **Log Review**: Monitor for errors weekly

### Updating ARC

```bash
# Update controller
helm upgrade github-arc-system \
  --namespace ibm-github-arc-system \
  oci://ghcr.io/actions/actions-runner-controller-charts/gha-runner-scale-set-controller

# Update runners
helm upgrade github-arc-runners \
  --namespace ibm-github-arc-runners \
  --reuse-values \
  oci://ghcr.io/actions/actions-runner-controller-charts/gha-runner-scale-set
```

## 🐛 Troubleshooting

For detailed troubleshooting, see **deployment-plan.md** sections:
- Pods stuck in Pending state
- Runners not picking up jobs
- Permission denied errors
- Image pull errors

Quick diagnostic commands:
```bash
# Check pod status
oc describe pod <pod-name> -n <namespace>

# Check logs
oc logs <pod-name> -n <namespace>

# Check events
oc get events -n <namespace> --sort-by='.lastTimestamp'
```

## 📚 Additional Resources

- [GitHub ARC Documentation](https://docs.github.com/en/actions/hosting-your-own-runners/managing-self-hosted-runners-with-actions-runner-controller)
- [OpenShift Security Context Constraints](https://docs.openshift.com/container-platform/latest/authentication/managing-security-context-constraints.html)
- [Original Red Hat Article](https://developers.redhat.com/articles/2025/02/17/how-securely-deploy-github-arc-openshift)
- [Helm Documentation](https://helm.sh/docs/)
- [GitHub Actions Documentation](https://docs.github.com/en/actions)

## 🤝 Contributing

If you find issues or have improvements:
1. Document the issue in the Notes section of quick-start-checklist.md
2. Update the relevant documentation
3. Share learnings with your team

## 📝 License

This documentation is provided as-is for deploying GitHub ARC on OpenShift clusters.

## 🎓 Next Steps

After successful deployment:

1. **Document your configuration** - Save all YAML files and commands used
2. **Train your team** - Share this documentation with developers
3. **Set up monitoring** - Implement alerting for runner failures
4. **Create runbooks** - Document common issues and solutions
5. **Plan for scaling** - Determine when additional runner groups are needed
6. **Schedule maintenance** - Plan regular updates and PAT rotation
7. **Review security** - Conduct periodic security audits

---

**Ready to deploy?** Start with [deployment-plan.md](deployment-plan.md) for the complete step-by-step guide!
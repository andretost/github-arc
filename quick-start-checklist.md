# GitHub ARC OpenShift - Quick Start Checklist

Use this checklist to track your deployment progress. Check off each item as you complete it.

## Pre-Deployment

- [ ] OpenShift cluster access verified (`oc whoami`)
- [ ] `oc` CLI installed and authenticated
- [ ] `helm` CLI installed (version 3.x)
- [ ] GitHub Personal Access Token created with required permissions
- [ ] GitHub repository/organization URL identified
- [ ] Network connectivity from cluster to GitHub verified

## Configuration Files Prepared

- [ ] `github-arc-scc.yaml` - SecurityContextConstraint
- [ ] `github-arc-clusterrole.yaml` - ClusterRole definition
- [ ] `values.yaml` - Runner security configuration
- [ ] `test-arc.yml` - Test workflow file

## Environment Variables Set

```bash
export GITHUB_ARC_SYSTEM_NAMESPACE="ibm-github-arc-system"
export GITHUB_ARC_SYSTEM_INSTALLATION_NAME="github-arc-system"
export GITHUB_ARC_RUNNER_NAMESPACE="ibm-github-arc-runners"
export GITHUB_ARC_RUNNER_INSTALLATION_NAME="github-arc-runners"
export GITHUB_CONFIG_URL="https://github.com/<your_enterprise/org/repo>"
export GITHUB_PAT="<your_github_pat>"
```

- [ ] All environment variables exported
- [ ] GitHub credentials verified

## Deployment Steps

### Phase 1: Security Setup
- [ ] SecurityContextConstraint created (`oc apply -f github-arc-scc.yaml`)
- [ ] SCC verified (`oc get scc github-arc`)
- [ ] ClusterRole created (`oc apply -f github-arc-clusterrole.yaml`)
- [ ] ClusterRole verified (`oc get clusterrole system:openshift:scc:github-arc`)

### Phase 2: ARC System Deployment
- [ ] ARC system deployed via Helm
- [ ] System namespace created (ibm-github-arc-system)
- [ ] Controller pod running (`oc get pods -n ibm-github-arc-system`)
- [ ] No errors in controller logs

### Phase 3: Runner Deployment
- [ ] `values.yaml` file created with security settings
- [ ] Runner scale set deployed via Helm
- [ ] Runner namespace created (ibm-github-arc-runners)
- [ ] Listener pod running in system namespace

### Phase 4: Permissions
- [ ] RoleBinding created for runner ServiceAccount
- [ ] Binding verified (`oc get rolebinding -n ibm-github-arc-runners`)
- [ ] No permission errors in logs

### Phase 5: Testing
- [ ] Test workflow file created in GitHub repository
- [ ] Workflow triggered (manual or push)
- [ ] Runner pod spins up in OpenShift
- [ ] Workflow completes successfully
- [ ] Runner pod terminates after completion
- [ ] Verified user ID 1001 and group ID 123 in runner

## Post-Deployment

- [ ] Monitoring set up for system namespace
- [ ] Monitoring set up for runner namespace
- [ ] Resource usage checked
- [ ] Configuration backed up
- [ ] Documentation updated with actual values used
- [ ] Team notified of new runner availability

## Verification Commands

Run these commands to verify deployment:

```bash
# Check all pods
oc get pods -n ibm-github-arc-system
oc get pods -n ibm-github-arc-runners

# Check SCC assignment
oc get pod <runner-pod> -n ibm-github-arc-runners -o jsonpath='{.metadata.annotations.openshift\.io/scc}'

# View logs
oc logs -n ibm-github-arc-system -l app.kubernetes.io/name=gha-rs-controller --tail=50
oc logs -n ibm-github-arc-system -l app.kubernetes.io/part-of=gha-rs-github-arc-runners --tail=50

# Check events
oc get events -n ibm-github-arc-system --sort-by='.lastTimestamp' | tail -20
oc get events -n ibm-github-arc-runners --sort-by='.lastTimestamp' | tail -20
```

## Success Criteria

✅ All items checked above
✅ Controller pod: Running
✅ Listener pod: Running  
✅ Test workflow: Completed successfully
✅ Runner pod: Used correct SCC (github-arc)
✅ Security context: uid=1001, gid=123
✅ No error messages in logs

## Troubleshooting Quick Reference

| Issue | Quick Check | Solution Reference |
|-------|-------------|-------------------|
| Pods pending | `oc describe pod <pod>` | See deployment-plan.md "Pods stuck in Pending" |
| No runner pickup | Check listener logs | See deployment-plan.md "Runners not picking up jobs" |
| Permission errors | Check SCC assignment | See deployment-plan.md "Permission denied errors" |
| Image pull errors | Test connectivity | See deployment-plan.md "Image pull errors" |

## Next Steps After Successful Deployment

1. [ ] Document actual configuration values used
2. [ ] Share runner name with development team
3. [ ] Update CI/CD pipelines to use new runners
4. [ ] Schedule PAT rotation (90 days)
5. [ ] Set up alerting for runner failures
6. [ ] Plan for additional runner groups if needed

## Notes

Use this space to record deployment-specific information:

- **Deployment Date**: _______________
- **Deployed By**: _______________
- **GitHub Config URL**: _______________
- **Runner Installation Name**: _______________
- **Special Configurations**: _______________
- **Issues Encountered**: _______________
- **Resolutions Applied**: _______________

---

**Tip**: Keep this checklist handy for future deployments or when deploying additional runner groups!
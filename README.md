# Troublemaker for Rancher

Create an intentionally broken Rancher environment in DO, AWS, or KVM to practice troubleshooting common issues.

This tool creates a single node Rancher cluster on RKE2 and a downstream custom RKE2 cluster.

Once the clusters and Rancher are online, a script will run to break the cluster and provide a short summary of the issue and required login information.

Once you have completed troubleshooting and correcting the issue, please run the check.sh script generated to confirm your results.

> Initially written as part of [SUSE Hack Week 24](https://hackweek.opensuse.org/24/projects)

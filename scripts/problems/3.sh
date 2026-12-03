#!/bin/bash
#RKE2 Downstream uninstalled

MainDir=asdf
SSHUSER=asdf
IP=$(grep workload_node_ip $MainDir/connection_info | cut -d'"' -f2)
SSH="ssh $SSHUSER@$IP -i $MainDir/id_rsa -o StrictHostKeyChecking=no -C sudo"

until [ "$SSH /var/lib/rancher/rke2/bin/kubectl --kubeconfig=/etc/rancher/rke2/rke2.yaml apply -f https://raw.githubusercontent.com/skynet86/hello-world-k8s/refs/heads/master/hello-world.yaml &> /dev/null" ]; do
  sleep 10
done

sleep 5

$SSH /usr/local/bin/rke2 etcd-snapshot save --etcd-snapshot-dir /home/ec2-user &> /dev/null
snapshot=$($SSH ls on-demand*)
sed -i "s|SNAPSHOT=.*$|SNAPSHOT=$snapshot|" $MainDir/scripts/checks/3.sh 
$SSH /usr/local/bin/rke2-uninstall.sh &> /dev/null

echo "RKE2 isn't working on the downstream cluster. Please get the app back online. The node cannot be replaced. There is a snapshot on the node."

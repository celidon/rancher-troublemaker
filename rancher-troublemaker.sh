#!/bin/bash

MainDir=$(pwd)
grep -rl 'MainDir=' $MainDir/scripts | xargs sed -i "s|MainDir=.*$|MainDir=$MainDir|"

MAX_PROBLEM=$(ls -1 $MainDir/scripts/problems | wc -l)

#Check for terraform or opentofu
TFCMD=$(command -v tofu || command -v terraform)
if [ -z $TFCMD ]; then
  echo "Please ensure that OpenTofu or Terraform is installed and in your path"
  exit 1
fi

#Check for Helm and kubectl
if ! command -v kubectl &>/dev/null; then
  echo "Please ensure that kubectl is installed and in your path"
  exit 1
fi
if ! command -v helm &> /dev/null; then
  echo "Please ensure that Helm is installed and in your path"
  exit 1
fi

#Check for openssl
if ! command -v openssl &>/dev/null; then
  echo "Please ensure that openssl is installed and in your path"
  exit 1
fi

USAGE=$(cat <<EOF

 Usage: $0 [arguments]

 Arguments:
   -r         Random Problem
   -A         All Problems
   -[N]       Problem Number N (N must be between 1 and $MAX_PROBLEM)


EOF
)

problem=$(echo $1 | tr -d -)

#Check for valid arguments

if [ ! -z $2 ]; then
  echo "Too many arguments"
  echo "$USAGE"
  exit 1
elif [[ $# -eq 0 ]] || [ $1 == "-r" ]; then
  echo "Selecting random problem"
  problem=$(( $RANDOM % $MAX_PROBLEM + 1 ))
elif [ $1 == "-h" ]; then
  echo "$USAGE"
  exit
elif ( [ $problem != "A" ] && [[ ! "$problem" =~ ^[0-9]+$ ]] ) || ( [[ "$problem" =~ ^[0-9]+$ ]] && ( [ $problem -lt 1 ] || [ $problem -gt $MAX_PROBLEM ] ) ); then
    echo "Please select a valid problem option"
    echo "$USAGE"
    exit 1
fi

while true; do
  read -rp $'Please choose where you would like your lab built from one of the following: aws do kvm\n' PROVIDER
  case $PROVIDER in
    aws)
      #Check for AWS creds
      if [ -z $AWS_ACCESS_KEY_ID ] || [ -z $AWS_SECRET_ACCESS_KEY ]; then
        if [ -s $MainDir/aws_creds.env ]; then
          export $(egrep -v "(^#.*|^$)" aws_creds.env | xargs)
        fi  
        if [ -z $AWS_ACCESS_KEY_ID ] || [ -z $AWS_SECRET_ACCESS_KEY ]; then
          echo "Please export your AWS credentials or save them in aws_creds.env"
          exit 1
        fi
      fi
      grep -rl 'SSHUSER' $MainDir/scripts | xargs sed -i "s|SSHUSER=.*$|SSHUSER=ec2-user|"
      break
      ;;
    do)
      #Check for DO creds
      if [ -z $DIGITALOCEAN_TOKEN ] && [ -z $DIGITALOCEAN_ACCESS_TOKEN ]; then
        if [ -s $MainDir/do_creds.env ]; then
          export $(egrep -v "(^#.*|^$)" do.env | xargs)
        fi  
        if [ -z $DIGITALOCEAN_TOKEN ] && [ -z $DIGITALOCEAN_ACCESS_TOKEN ]; then
          echo "Please export your DigitalOcean credentials or save them in do_creds.env"
          exit 1
        fi
      fi
      grep -rl 'SSHUSER' $MainDir/scripts | xargs sed -i "s|SSHUSER=.*$|SSHUSER=root|"
      break
      ;;
    kvm)
      virsh version &> /dev/null || { echo "Ensure libvirtd/virtqemud is running and user '$USER' is in the 'libvirt' group."; exit 1; } 
      read -rp $'Please specifiy the libvirt URI you want to use [qemu:///system]\n' TF_VAR_libvirt_uri 
      TF_VAR_libvirt_uri="${TF_VAR_libvirt_uri:-qemu:///system}"
      virsh -c $TF_VAR_libvirt_uri version &>/dev/null || { echo "Error: Cannot connect to $TF_VAR_libvirt_uri. Ensure libvirtd/virtqemud is running and user '$USER' is in the 'libvirt' group."; exit 1; }
      export TF_VAR_libvirt_uri=$TF_VAR_libvirt_uri
      grep -rl 'SSHUSER' $MainDir/scripts | xargs sed -i "s|SSHUSER=.*$|SSHUSER=root|"
      break
      ;;
    *)
      echo "Invalid option. Please try again."
      ;;
    esac
done

grep -rl 'PROVIDER' $MainDir/scripts | xargs sed -i "s|PROVIDER=.*$|PROVIDER=$PROVIDER|"
sed -i "s|PROVIDER=.*$|PROVIDER=$PROVIDER|" $MainDir/cleanup.sh

export TF_VAR_prefix="$USER-troublemaker"
COUNT=0
echo "Building lab environment in $PROVIDER. This might take some time."
cd $MainDir/tf/$PROVIDER
$TFCMD init -upgrade >/dev/null
until $TFCMD apply --auto-approve &> /dev/null; do
  echo "Still building environment..."
  COUNT=$(( $COUNT + 1 ))
  if [ $COUNT -eq 5 ]; then
    cd $MainDir
    echo "Build failed. Please double check your credentials and try again"
    exit 1
  fi
done
$TFCMD output > $MainDir/connection_info

cd $MainDir
echo "Initial Rancher Password: mwCHPvFr3xeT" >> $MainDir/connection_info
echo "SSH Key: $MainDir/id_rsa" >> $MainDir/connection_info
cp $MainDir/tf/$PROVIDER/id_rsa $MainDir/

echo "Giving downstream time to come up"
sleep 60
COUNT=0
until kubectl --kubeconfig=$MainDir/tf/$PROVIDER/kube_config_workload.yaml get nodes &>/dev/null; do
  echo "Still waiting on downstream"
  COUNT=$(( $COUNT + 1 ))
  if [ $COUNT -eq 10 ]; then
    cd $MainDir
    echo "[WARN] Downstream is inaccessible via original Rancher Kubeconfig."
    break
  fi
  sleep 60
done

echo "Lab deployed. Making trouble, causing problems, and breaking things"
sleep 10

case $problem in
  A)
    echo "Using all problems"
    echo '' > $MainDir/check.sh
    for i in $(seq 1 $MAX_PROBLEM); do
      $MainDir/scripts/problems/$i.sh
      cat $MainDir/scripts/checks/$i.sh >> $MainDir/check.sh
      sleep 10
    done
    ;;
  [1-$MAX_PROBLEM])
    $MainDir/scripts/problems/$problem.sh
    cat $MainDir/scripts/checks/$problem.sh > ./check.sh
    echo
    ;;
esac

echo 'echo -e "$GREEN ALL CHECKS PASSED $NC"' >> $MainDir/check.sh
chmod +x $MainDir/check.sh

echo "Connection information (URLs, IPs, Keys) is stored in $MainDir/connection_info"
echo "When you believe that you have solved the problem, run $MainDir/check.sh to confirm"
echo 'Each problem has multiple checks. You will see a green "ALL CHECKS PASSED" message once all the checks for your current scenario succeed.'
echo "When you are done with the lab environment, run $MainDir/cleanup.sh to delete the lab resources" 

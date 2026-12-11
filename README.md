# Ansible AWX Setup on a Vagrant VM (Docker Compose)

![Vagrant](https://img.shields.io/badge/Vagrant-1868F2?logo=vagrant&logoColor=white)
![VirtualBox](https://img.shields.io/badge/VirtualBox-21416B?logo=virtualbox&logoColor=white)
![Ansible AWX](https://img.shields.io/badge/Ansible_AWX-17.1.0-EE0000?logo=ansible&logoColor=white)
![Docker](https://img.shields.io/badge/Docker_Compose-2496ED?logo=docker&logoColor=white)

Step-by-step creation of a self-hosted **Ansible AWX 17.1.0** automation controller on a Vagrant VM, installed with Docker Compose.

## Table of Contents
1. [Project Overview & Screenshots](#1-project-overview--screenshots)
2. [Tech Stack](#2-tech-stack)
3. [Project Workflow](#3-project-workflow)
4. [Deployment Steps](#4-deployment-steps)
5. [Troubleshooting](#5-troubleshooting)
6. [Authors](#6-authors)

---

## 1. Project Overview & Screenshots

### Objectives
- Stand up a **central automation controller** with a web UI, REST API, credentials store, inventories and job history.
- Build it on a **reproducible Vagrant VM**, so it can be destroyed and recreated at any time.
- Learn how AWX works internally by installing it from the official installer rather than using a pre-built appliance.

### The environment

| Item | Detail |
|------|--------|
| AWX VM | Ubuntu 22.04 (Jammy), Vagrant + VirtualBox on Windows |
| Address | `192.168.56.22` (host-only network `192.168.56.0/24`) |
| AWX version | 17.1.0 |
| Install method | Official installer, Docker Compose |
| Container runtime | Docker CE |
| Resources | 4 GB RAM, 2 CPUs |

### Screenshot

**AWX dashboard:** the web UI at `http://192.168.56.22` after the first login, showing 1 host, 1 inventory, 1 project and no failures.

![AWX dashboard](images/awx-dashboard.jpg)

---

## 2. Tech Stack

| Category | Tools |
|----------|-------|
| Provisioning | Vagrant, VirtualBox (plugins: `vagrant-hostmanager`, `vagrant-vbguest`) |
| Automation controller | Ansible AWX 17.1.0 |
| AWX runtime | Docker CE, Docker Compose (containers: web, task, PostgreSQL, Redis) |
| Installer | Ansible (the AWX installer is an Ansible playbook) |
| Operating system | Ubuntu 22.04 (Jammy) |
| Host machine | Windows, PowerShell |

---

## 3. Project Workflow

```mermaid
flowchart LR
    ADM["Administrator<br/>Browser on Windows host"] -->|"HTTP :80"| WEB

    subgraph AWXVM["AWX VM - 192.168.56.22 (Vagrant + VirtualBox)"]
        direction TB
        WEB["awx_web"] --- TASK["awx_task"]
        TASK --- PG[("awx_postgres")]
        TASK --- RD[("awx_redis")]
    end
```

**Setup flow:** create the VM with internet access, install Docker and Ansible, download the AWX 17.1.0 installer, edit the installer inventory, pre-pull the Redis and PostgreSQL images, run the install playbook, and verify the four containers and the web UI.

**Runtime flow:** the administrator opens the web UI served by `awx_web`. Jobs are executed by `awx_task`, with PostgreSQL holding the data and Redis handling queueing.

---

## 4. Deployment Steps

### Prerequisites
- Windows host with [VirtualBox](https://www.virtualbox.org/), [Vagrant](https://www.vagrantup.com/) and Git
- At least 4 GB of free RAM and 2 CPUs for the AWX VM
```bash
vagrant plugin install vagrant-hostmanager
vagrant plugin install vagrant-vbguest
```

### Step 1: Create the AWX VM
Use a recent Ubuntu box (`ubuntu/jammy64`), give the VM enough resources, and allow a long boot timeout. Adapter 1 must stay **NAT**, because it is the VM's only path to the internet. The private network is added as a second adapter.
```ruby
# Vagrantfile (example)
Vagrant.configure("2") do |config|
  config.vm.box          = "ubuntu/jammy64"
  config.vm.hostname     = "awx"
  config.vm.boot_timeout = 600
  config.vm.network "private_network", ip: "192.168.56.22"
  config.vm.provider "virtualbox" do |vb|
    vb.memory = 4096
    vb.cpus   = 2
    vb.gui    = true                                  # optional: shows the VM console, useful when a boot fails
    vb.customize ["modifyvm", :id, "--nic1", "nat"]   # NIC 1 = NAT (internet access)
  end
end
```
```bash
vagrant up
vagrant ssh
```

### Step 2: Check internet access
The installer pulls container images, so confirm the VM can reach the internet before going further. DNS working is not enough, so test a real connection:
```bash
ip a                                              # expect two adapters: NAT and 192.168.56.22
curl -sI https://registry-1.docker.io/v2/ | head -n 1
# HTTP/1.1 401 Unauthorized   <- this is good: the Docker registry answered
```

### Step 3: Install the prerequisites
```bash
sudo apt-get update
sudo apt-get install -y git python3-pip curl

# Docker CE (convenience script, fine for a lab)
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker $USER && newgrp docker

# Ansible and Docker Compose
sudo pip3 install ansible docker-compose
```
> `docker-compose-plugin` is not available in Ubuntu Jammy's own repositories, so Docker Compose is installed with `pip3 install docker-compose`. If you automate this step in a provisioning script, add a fallback that does the same when the apt package is not found.

### Step 4: Download the AWX 17.1.0 installer
```bash
git clone -b 17.1.0 https://github.com/ansible/awx.git
cd awx/installer
```

### Step 5: Configure the installer inventory
Open `inventory` and set at least these values:
```ini
# dockerhub_base=ansible          <- commented out, so the installer builds the AWX image locally
awx_task_hostname=awx
awx_web_hostname=awxweb
postgres_data_dir="~/.awx/pgdocker"
host_port=80
docker_compose_dir="~/.awx/awxcompose"
pg_password=<strong-password>
admin_user=admin
admin_password=<strong-password>
secret_key=<random-string>
project_data_dir=/var/lib/awx/projects
```
Generate the secret key with `openssl rand -hex 32`.

> There are no separate `awx_web` and `awx_task` images on Docker Hub to pull (for example `ansible/awx_web:17.1.0`). With `dockerhub_base` commented out, the installer builds the AWX image itself, so the first run takes longer. Only Redis and PostgreSQL come from Docker Hub.

### Step 6: Pre-pull the Redis and PostgreSQL images
Pulling them first makes sure a network problem shows up here and not halfway through the installer:
```bash
docker pull redis
docker pull postgres:12
docker images
```

### Step 7: Run the installer
```bash
ansible-playbook -i inventory install.yml
```
If it fails, fix the cause (see Troubleshooting) and run the same command again. It is safe to re-run.

### Step 8: Verify the installation
```bash
docker ps          # awx_web, awx_task, awx_postgres and awx_redis should be running
curl http://192.168.56.22/api/v2/ping/
```
Open `http://192.168.56.22` in a browser and log in with the `admin_user` and `admin_password` from Step 5. Wait a few minutes after the install if the page is still loading, while the database migrations finish.

### What's next
Once AWX is running, the usual first configuration is:
- a **Machine credential** for SSH access to your hosts
- an **Inventory** with your hosts and groups
- a **Project** that holds your playbooks (Manual or Git)
- a **Job Template** that ties them together

---

## 5. Troubleshooting

| # | Problem | Root cause | Solution |
|---|---------|-----------|----------|
| 1 | The VM fails to boot or provision correctly | Outdated Ubuntu box, plus a boot timeout and resources that were too small | Increased `boot_timeout`, gave the VM more RAM and CPUs, switched to `ubuntu/jammy64`, and turned on GUI mode to watch the boot |
| 2 | The provisioning script fails with `404` errors when installing packages | Old package references pointing to outdated Ubuntu mirrors | Updated the apt sources, ran `apt-get update`, and moved to a newer Ubuntu base box |
| 3 | `E: Unable to locate package docker-compose-plugin` | The package is not available in the Ubuntu Jammy repositories | Added a fallback to install Docker Compose with `pip3 install docker-compose` |
| 4 | The AWX installer fails while pulling the Redis image | The VM had only the private network adapter, so it had no outbound internet access | Edited the Vagrantfile to add a NAT adapter next to the private one, then ran `vagrant reload` |
| 5 | DNS resolves `docker.io`, but `ping` shows 100% packet loss | Names resolved, but packets were blocked by the adapter or firewall settings | Tested with `curl https://registry-1.docker.io/v2/` instead of ping and confirmed connectivity after the NAT fix |
| 6 | `docker pull ansible/awx_web:17.1.0` fails | AWX 17.1.0 does not publish separate web and task images on Docker Hub | Pulled only Redis and PostgreSQL by hand, then re-ran the installer, which built the AWX image locally |
| 7 | The first migrations fail and the AWX containers do not start | The Redis and PostgreSQL images were missing because of the connectivity problem during the first installer run | Fixed the networking, pre-pulled the images, and re-ran the installer. The AWX containers started and the UI opened at `http://192.168.56.22` |

### Key lessons
- Always make sure the VM has a **NAT or public adapter** for internet access. A private network alone is not enough.
- Write provisioning scripts that are **idempotent**, with guards, so a failed run can simply be repeated.
- AWX builds its own web and task image. **Only Redis and PostgreSQL need to be pre-pulled.**
- **DNS resolution is not connectivity.** Adapter and firewall settings matter, so test with a real connection such as `curl`, not just `ping`.

---

## 6. Authors

| Name | Role | Contribution |
|------|------|--------------|
| **Omar Mohamed Amin Youssef** | DevOps and Application Support Engineer | Built the AWX VM, installed and configured AWX, and wrote the documentation |

Contact: omarmohamedamin0793@gmail.com

**Acknowledgments:** the Ansible AWX project, Ansible and Docker.

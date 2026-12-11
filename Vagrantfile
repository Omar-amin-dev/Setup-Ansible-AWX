Vagrant.configure("2") do |config|
  if Vagrant.has_plugin?("vagrant-hostmanager")
    config.hostmanager.enabled     = true
    config.hostmanager.manage_host = true
  end

  config.vm.define "awx" do |awx|
    awx.vm.box          = "ubuntu/jammy64"
    awx.vm.hostname     = "awx"
    awx.vm.boot_timeout = 900

    awx.vm.network "private_network", ip: "192.168.56.22"

    awx.vm.provider "virtualbox" do |vb|
      vb.memory = "4096"    # ← reduced from 6144 to 4096
      vb.cpus   = 2
      vb.gui    = false
      vb.customize ["modifyvm", :id, "--paravirtprovider", "kvm"]  # ← add this
    end

    if Vagrant.has_plugin?("vagrant-vbguest")
      awx.vbguest.auto_update = false
    end

    awx.vm.provision "shell", path: "script/awxpreinstall.sh", privileged: true
  end
end
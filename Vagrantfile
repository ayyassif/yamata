Vagrant.configure("2") do |config|
  config.vm.box = "yamata/debian-trixie"
  config.vm.box_url = "https://github.com/hlaadiou/yamata/releases/download/v1.0.0/debian-trixie.box"
  config.vm.box_download_checksum_type = "sha256"
  config.vm.box_download_checksum = "d2714adb0a2e29c10a6bb15b4d1fc4020a8b424b3b880844277441cb876af2b7"

  config.vm.hostname = "iot-workstation"
  config.vm.synced_folder "./project", "/home/vagrant/project"

  config.vm.provider "virtualbox" do |vb|
    vb.name = "yamata-workstation-trixie"
    vb.memory = 4096
    vb.cpus = 2
    vb.customize ["modifyvm", :id, "--nested-hw-virt", "on"]
    vb.customize ["modifyvm", :id, "--natdnshostresolver1", "on"]
  end

  config.vm.provision "ansible_local" do |ansible|
    ansible.playbook = "ansible/workstation.yml"
  end
end

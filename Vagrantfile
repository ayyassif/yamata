release = File.readlines(File.join(__dir__, "box-release.env"), chomp: true).to_h { |line| line.split("=", 2) }
version = release.fetch("RELEASE_VERSION")
published_box = version == "v1.0.0" ? "yamata/debian-trixie" : "yamata/debian-trixie-#{version}"

Vagrant.configure("2") do |config|
  config.vm.box = ENV.fetch("YAMATA_BOX_NAME", published_box)
  if config.vm.box == published_box
    config.vm.box_url = "https://github.com/hlaadiou/yamata/releases/download/#{version}/debian-trixie.box"
    config.vm.box_download_checksum_type = "sha256"
    config.vm.box_download_checksum = release.fetch("RELEASE_BOX_DIGEST")
  end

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

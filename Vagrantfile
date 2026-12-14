Vagrant.configure("2") do |config|

  # Shared folder for passing Enrollment Tokens and Configs between VMs
  config.vm.synced_folder ".", "/vagrant"

  ########################################
  # SOC SIEM VM (Ubuntu 22.04 Jammy)
  ########################################
  config.vm.define "soc" do |soc|
    soc.vm.box = "ubuntu/jammy64"
    soc.vm.hostname = "soc-siem"

    soc.vm.network "private_network", ip: "192.168.56.20"

    soc.vm.provision "shell",
      path: "provision/soc.sh",
      privileged: true

    soc.vm.provider "virtualbox" do |vb|
      vb.name = "soc-siem-lab"
      vb.memory = 12288 # 12GB RAM
      vb.cpus = 4       # 4 cores for CPU
      
      vb.linked_clone = true
      vb.customize ["modifyvm", :id, "--ioapic", "on"]
      # Enable nested VT-x (Required for some Elastic Defend features)
      vb.customize ["modifyvm", :id, "--nested-hw-virt", "on"] 
    end
  end

  ########################################
  # WINDOWS ENDPOINT VM (Windows 11)
  ########################################
  config.vm.define "win11" do |win|
    win.vm.box = "gusztavvargadr/windows-11"
    win.vm.box_server_url = "https://registry.vagrant.gusztavvargadr.me"
    win.vm.hostname = "win11-endpoint"

    win.vm.network "private_network", ip: "192.168.56.30"

    # WinRM Configuration
    win.vm.communicator = "winrm"
    win.vm.boot_timeout = 1200
    win.winrm.transport = :plaintext
    win.winrm.basic_auth_only = true
    win.winrm.timeout = 1800

    # Provisioning
    win.vm.provision "shell" do |s|
      s.path = "provision/agent.ps1"
      s.privileged = true
      # Ensures the script runs in a session that can interact with the desktop if needed
      s.powershell_elevated_interactive = true 
    end

    win.vm.provider "virtualbox" do |vb|
      vb.name = "win11-endpoint-lab"
      vb.memory = 8192  # 8GB RAM
      vb.cpus = 4       # 4 CPU cores
      
      vb.linked_clone = true
      vb.customize ["modifyvm", :id, "--vram", "128"]                   # for Video Memory
      vb.customize ["modifyvm", :id, "--graphicscontroller", "vmsvga"]
      vb.customize ["modifyvm", :id, "--nested-hw-virt", "on"]
    end
  end
end

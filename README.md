# Simple-VPS-Setup-Script
This script generated from ChatGPT mainly for myself when I have to setup a new VPS or non-desktop environment linux.

***Works only Debian/Ubuntu based distro with root only.***

---

The script will:
1. Create a new Linux user.
2. Add the user to the sudo group.
3. Install Docker Engine using Docker's official APT repository.
4. Install Docker Compose (plugin).
5. Add the new user to the docker group.
6. Configure the user's SSH public key.
7. Disable SSH login for root.
8. Disable SSH password authentication.
9. Enforce public-key authentication for SSH.
10. Validate the SSH configuration before applying it.

---

**Make sure to have ssh key ready and put them in the file of the VPS or linux server.**

to run the script: 

```
wget https://raw.githubusercontent.com/Slebby/Simple-VPS-Setup-Script/refs/heads/main/server-setup.sh

chmod +x server-setup.sh

./server-setup.sh <username> /path/to/pulic-key.pub
```

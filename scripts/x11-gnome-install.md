To get GNOME running on X11 in your manual Arch Linux install, you'll need to install the Xorg display server, the GNOME desktop, and its display manager (GDM). Then, you'll configure GDM to default to an X11 session.

Here is the step-by-step process with commands and explanations.

### ⚙️ Step 1: Update Your System
Before installing any new software, it's crucial to update your package database and system.
```bash
sudo pacman -Syu
```


### 🖥️ Step 2: Install Xorg and Drivers
Xorg is the foundational X11 display server that manages graphical output, keyboard, and mouse input.
```bash
sudo pacman -S xorg xorg-server xorg-apps xf86-input-libinput
sudo pacman -S xf86-video-intel
```

- **AMD:** `sudo pacman -S xf86-video-amdgpu`
- **NVIDIA (Open Source):** `sudo pacman -S xf86-video-nouveau`
- **NVIDIA (Proprietary):** `sudo pacman -S nvidia nvidia-utils`

### 🧩 Step 3: Install GNOME
Now, install the GNOME desktop environment. The `gnome` package group includes the core desktop, GNOME Shell, and a set of standard applications.
```bash
sudo pacman -S gnome
sudo pacman -S gnome-shell gnome-control-center gnome-terminal nautilus
```
This gives you the desktop shell, settings, terminal, and file manager, allowing you to add other applications later.

### 🔧 Step 4: Configure GDM to Default to X11
GNOME uses the GNOME Display Manager (GDM) for its graphical login screen. By default, GDM will likely start a Wayland session, but you can configure it to default to X11 instead.

First, install GDM if it wasn't included in your GNOME installation:
```bash
sudo pacman -S gdm
```

Next, edit the GDM configuration file to disable Wayland and force the X11 backend:
```bash
sudo nano /etc/gdm/custom.conf
```
In this file, find the line that says `#WaylandEnable=false` and **uncomment it** by removing the `#`. If the line is not there then add it under the `[daemon]` section. It should look like this:
```ini
[daemon]
WaylandEnable=false
```
This setting tells GDM to use the Xorg backend by default.

### 🚀 Step 5: Enable and Start GDM
Now, enable the GDM service so it starts automatically on boot, and then start it immediately.
```bash
sudo systemctl enable gdm.service
sudo systemctl start gdm.service
```
- `enable`: Configures the system to launch GDM at boot.
- `start`: Launches GDM right away without requiring a reboot.

You should now be greeted by the GDM login screen. If you click on your username, you should see a gear icon or a session menu that allows you to confirm you are using "GNOME on Xorg" or a similar X11 session option.

### 💡 Alternative: Starting GNOME on X11 Manually
If you prefer not to use a display manager (GDM), you can start GNOME on X11 manually from the console using `startx`. To do this, create or edit your `~/.xinitrc` file and add the following lines:
```bash
export XDG_SESSION_TYPE=x11
export GDK_BACKEND=x11
exec gnome-session
```
After saving the file, you can launch the graphical session by simply typing `startx`.

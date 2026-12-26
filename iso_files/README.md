We've reached the point where we can start treating this as an **independent Arch-based Linux distribution**.

I've started developing the ISO builder under the temporary name **ArchRice Live 0.1**.

:chatgpt-content-reference{index="0"}[ArchRice-Live-0.1.zip](sandbox:/workspace/scratch/6edbcc1576c8/ArchRice-Live-0.1.zip)

## 1. Distribution architecture

We will use your existing Arch VM as the reference system and Archiso as our build engine.

```mermaid
flowchart TD
    A[Existing Arch VM] --> B[Desktop configuration and assets]
    C[archRicePack] --> B
    D[Archived Arch packages] --> E[Custom Archiso profile]
    B --> E
    E --> F[Bootable Live ISO]
    F --> G[Live desktop]
    F --> H[Graphical installer]
    H --> I[Installed distribution]
```

This approach lets us rebuild the distribution whenever we update our repositories without carrying over personal files, passwords, browser sessions or machine-specific configurations.

## 2. Development roadmap

| Phase | Objective | Status |
|---|---|---|
| 1 | Live ISO builder | Implemented |
| 2 | Boot into our customised GNOME desktop | Awaiting VM testing |
| 3 | Distribution branding and boot splash | Planned |
| 4 | Integrate our custom Ploader bootloader | Planned |
| 5 | Graphical installation using Calamares | Planned |
| 6 | Package repository and update mechanism | Planned |
| 7 | Independent distribution release | Planned |

## 3. What the first ISO will contain

- GNOME 48.5 with native X11
- MacTahoe Dark Blue theme
- Our custom Arch-style dock
- Rice Top Bar and application overlay
- Papirus Dark icons
- Project wallpaper and selected desktop settings
- VirtualBox graphical guest utilities
- Automatic live desktop login
- BIOS and UEFI boot support

I have retained our **21 September 2025 Arch snapshot** to preserve compatibility with our X11 environment. We will need a sustainable security update strategy before public release.

## 4. Let's build our first ISO

Download the ZIP inside your existing Arch VM and place it in Downloads.

Ensure you have approximately **15 GB of free disk space**, then run:

```bash
cd ~/Downloads && unzip ArchRice-Live-0.1.zip && cd ArchRice-Live-0.1 && bash start.sh
```

The builder will offer to install the required Archiso tools, collect the relevant desktop configuration and generate the ISO under:

```text
~/ArchRice-ISO/
```

## 5. What I have verified

- All 666 packages in the maximum package selection resolved successfully.
- The Archiso 85 profile passed validation.
- Both custom extension schemas compiled successfully.
- All four automated source tests passed.
- The ISO verification mechanism passed a disposable test image and rejected a corrupted checksum.

**The actual bootable ISO has not yet been built.** I cannot directly access your running VirtualBox VM from this workspace, so that build needs to execute inside your guest.

Our immediate milestone is simple. We should be able to create a completely new VirtualBox machine **without a virtual hard disk**, attach our ISO and boot directly into the desktop we have spent all this time building.

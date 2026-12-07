#!/bin/bash

# Bluetooth Quick Connect Menu
# MAC addresses and friendly names

declare -A DEVICES=(
    ["old_earphone"]="41:42:32:68:A9:BF"
    ["new_earphone"]="41:42:34:F9:E0:68"
    ["ibrahims_phone"]="98:AC:EF:8D:52:4C"
    ["samsung_tv"]="D4:9D:C0:50:9B:59"
)

connect_device() {
    local mac="$1"
    local name="$2"
    echo "Connecting to $name ($mac) ..."
    rfkill unblock bluetooth
    bluetoothctl power on >/dev/null 2>&1

    # Give bluetoothctl time to actually complete the async connection
    (echo -e "connect $mac\n"; sleep 5; echo -e "quit\n") | bluetoothctl > /tmp/bt_connect.log 2>&1

    # Check real connection state rather than scraping transient text
    if bluetoothctl info "$mac" | grep -q "Connected: yes"; then
        echo "Successfully connected to $name"
    else
        echo "Connection failed. Details:"
        tail -n 6 /tmp/bt_connect.log
        echo "Try manual: bluetoothctl -> connect $mac"
    fi
}

while true; do
#    clear
    echo "=============================="
    echo "   Bluetooth Quick Connect"
    echo "=============================="
    echo "1) Old Earphone"
    echo "2) New Earphone"
    echo "3) Ibrahim's Phone"
    echo "4) Samsung TV"
    echo "5) Quit"
    echo ""
    read -p "Enter choice (1-5): " choice

    case $choice in
        1) connect_device "${DEVICES[old_earphone]}" "Old Earphone" ;;
        2) connect_device "${DEVICES[new_earphone]}" "New Earphone" ;;
        3) connect_device "${DEVICES[ibrahims_phone]}" "Ibrahim's Phone" ;;
        4) connect_device "${DEVICES[samsung_tv]}" "Samsung TV" ;;
        5) echo "Bye!"; exit 0 ;;
        *) echo "Invalid choice. Press Enter to continue..."; read -r ;;
    esac
    echo ""
    read -p "Press Enter to return to menu..."
done

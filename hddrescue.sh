#!/bin/bash

# Get the directory where the script is actually stored
SCRIPT_DIR=$(dirname "$(readlink -f "$0")")

# --- Color Definitions ---
C_RESET='\033[0m'
C_RED='\033[0;31m'
C_GREEN='\033[0;32m'
C_YELLOW='\033[0;33m'
C_BLUE='\033[0;34m'
C_CYAN='\033[0;36m'
C_BOLD='\033[1m'
# -------------------------

# Default values
DRIVE_DIR=$SCRIPT_DIR/drive
IMG_DEST=$DRIVE_DIR/images
FOREMOST_OUT=$DRIVE_DIR/foremost_results
INPUT_FILE=""
SIZE_CONFIG=""
PERFORM_CORRUPTION_CHECK=false
LARGE_FILES_OUT=$DRIVE_DIR/filtered_files/large_files
OK_FILES_OUT=$DRIVE_DIR/filtered_files/ok_files

# Help function
usage() {
    echo "Usage: $0 [-d drive_dir] [-i image_destination_dir] [-o foremost_output_dir] [-f input_file] [-s size_config] [-k]"
    echo "  -d : Main directory for all output files (Default: ./drive)"
    echo "  -i : Directory to save .img.gz files (Default: <drive_dir>/images)"
    echo "  -o : Directory for foremost recovered files (Default: <drive_dir>/foremost_results)"
    echo "  -f : Path to an existing image file to process (for Option 4)"
    echo "  -s : Size configuration for filtering, e.g., 'jpg:100k,png:1M'"
    echo "  -k : Flag to run the corruption check"
    exit 1
}

# Parse Command Line Arguments
while getopts "d:i:o:f:s:kh" opt; do
    case $opt in
        d) DRIVE_DIR=$(readlink -f "$OPTARG") ;;
        i) IMG_DEST=$(readlink -f "$OPTARG") ;;
        o) FOREMOST_OUT=$(readlink -f "$OPTARG") ;;
        f) INPUT_FILE=$(readlink -f "$OPTARG") ;;
        s) SIZE_CONFIG="$OPTARG" ;;
        k) PERFORM_CORRUPTION_CHECK=true ;;
        h) usage ;;
        *) usage ;;
    esac
done

# If -d was specified, redefine the default output directories
if [[ -n "$DRIVE_DIR" ]]; then
    IMG_DEST=$DRIVE_DIR/images
    FOREMOST_OUT=$DRIVE_DIR/foremost_results
    LARGE_FILES_OUT=$DRIVE_DIR/filtered_files/large_files
    OK_FILES_OUT=$DRIVE_DIR/filtered_files/ok_files
fi

# Ensure directories exist
mkdir -p "$DRIVE_DIR" "$IMG_DEST" "$FOREMOST_OUT"

# Create info file with initial details
INFO_FILE="$DRIVE_DIR/info.txt"
echo "--- HDD Rescue Session Info ---" > "$INFO_FILE"
echo "Run Date: $(date)" >> "$INFO_FILE"
# Storing all passed arguments. Note: arguments with spaces will be quoted.
printf "Script Options: %q\n" "$@" >> "$INFO_FILE"
echo "-------------------------------------" >> "$INFO_FILE"

# Create filter directories if options are passed
if [[ -n "$SIZE_CONFIG" ]]; then
    mkdir -p "$LARGE_FILES_OUT"
fi
if [[ "$PERFORM_CORRUPTION_CHECK" = true ]]; then
    mkdir -p "$OK_FILES_OUT"
fi

# Helper function to perform the actual check on a single file
do_corruption_check() {
    local file="$1"
    local ext="${file##*.}"
    ext="${ext,,}" # to lowercase

    case "$ext" in
        # Images
        jpg|jpeg|png|gif|bmp|tif|tiff|heic)
            if command -v identify >/dev/null 2>&1; then
                identify -regard-warnings "$file" >/dev/null 2>&1
            else
                echo "Skipping $file: identify (imagemagick) not found." >&2
                return 0 # Assume OK if tool is missing
            fi
            ;;
        # Videos & Audio
        mp4|mov|avi|mkv|flv|webm|wmv|m4v|mpg|mpeg|mp3|wav)
            if command -v ffmpeg >/dev/null 2>&1; then
                ffmpeg -v error -i "$file" -f null - >/dev/null 2>&1
            else
                echo "Skipping $file: ffmpeg not found." >&2
                return 0 # Assume OK if tool is missing
            fi
            ;;
        # PDFs
        pdf)
            if command -v pdfinfo >/dev/null 2>&1; then
                pdfinfo "$file" >/dev/null 2>&1
            else
                echo "Skipping $file: pdfinfo (poppler-utils) not found." >&2
                return 0 # Assume OK if tool is missing
            fi
            ;;
        # Archives / New Office Docs
        zip|docx|xlsx|pptx)
            if command -v unzip >/dev/null 2>&1; then
                unzip -tqq "$file" >/dev/null 2>&1
            else
                echo "Skipping $file: unzip not found." >&2
                return 0 # Assume OK if tool is missing
            fi
            ;;
        rar)
            if command -v unrar >/dev/null 2>&1; then
                unrar t -inul "$file" # Test archive integrity silently
            else
                echo "Skipping $file: unrar not found." >&2
                return 0 # Assume OK if tool is missing
            fi
            ;;
        # Known uncheckable or other files are assumed to be OK
        *)
            return 0
            ;;
    esac
}

# Main function to find and move uncorrupted files in parallel
check_and_move_uncorrupted() {
    local source_dir=$1
    local dest_dir=$2
    mkdir -p "$dest_dir"

    echo "[+] --- Checking for uncorrupted files ---"
    echo "[+] Source: $source_dir"
    echo "[+] Destination for uncorrupted files: $dest_dir"
    
    local core_count
    core_count=$(nproc)
    echo "[+] Using up to $core_count parallel jobs. This may take a while..."

    # Export the helper function and directories so backgrounded subshells can use them
    export -f do_corruption_check
    export source_dir dest_dir

    # Find all files and process them in parallel
    find "$source_dir" -type f -print0 | while IFS= read -r -d $'\0' file; do
        (
            # This subshell runs in the background
            if do_corruption_check "$file"; then
                # If check passes (exit code 0), move the file, preserving path
                relative_path="${file#$source_dir/}"
                dest_path="$dest_dir/$relative_path"
                mkdir -p "$(dirname "$dest_path")"
                mv "$file" "$dest_path"
            fi
        ) &

        # A simple mechanism to limit the number of concurrent jobs
        if [[ $(jobs -r -p | wc -l) -ge $core_count ]]; then
            wait -n # Wait for any single job to finish
        fi
    done
    wait # Wait for all remaining background jobs to complete

    echo "[+] ----------------------------------------"
}

# Function to interactively select a folder
select_folder_interactive() {
    local prompt_message="$1"
    
    echo -e "\n$prompt_message"
    
    # Find all directories one level deep inside DRIVE_DIR
    mapfile -t folders < <(find "$DRIVE_DIR" -mindepth 1 -maxdepth 1 -type d)
    
    if [ ${#folders[@]} -eq 0 ]; then
        echo "No subdirectories found in $DRIVE_DIR to operate on."
        return 1 # return error code
    fi

    # Display a numbered list of directories
    for i in "${!folders[@]}"; do
        printf "%d) %s\n" "$((i+1))" "$(basename "${folders[$i]}")"
    done
    
    read -p "Choose a folder (number): " choice
    
    # Validate the user's choice
    if ! [[ "$choice" =~ ^[0-9]+$ ]] || [ "$choice" -lt 1 ] || [ "$choice" -gt ${#folders[@]} ]; then
        echo "Invalid choice."
        return 1
    fi
    
    # Echo the selected path to be captured by the caller
    echo "${folders[$((choice-1))]}"
    return 0
}

# Function to filter by size
filter_by_size() {
    local source_dir=$1
    local dest_dir=$2
    local config_str=$3

    echo "[+] --- Filtering files by size ---"
    echo "[+] Source: $source_dir"
    echo "[+] Destination for large files: $dest_dir"

    # Use an associative array for the size map with default values
    declare -A size_map=(
        # Common Images
        [jpg]="1M"
        [jpeg]="1M"
        [png]="500k"
        [gif]="500k"
        # Uncommon Images
        [tif]="5M"
        [tiff]="5M"
        [bmp]="2M"
        [psd]="10M"
        [raw]="15M"
        [heic]="1M"
        # Videos
        [mp4]="20M"
        [mpg]="20M"
        [mpeg]="20M"
        [mov]="20M"
        [avi]="20M"
        [mkv]="25M"
        [flv]="15M"
        [webm]="15M"
        [wmv]="20M"
        [m4v]="20M"
        # Audio
        [mp3]="3M"
        [wav]="10M"
        # Archives
        [zip]="5M"
        [rar]="5M"
        # Documents
        [pdf]="2M"
        [doc]="500k"
        [docx]="500k"
        [xls]="200k"
        [xlsx]="200k"
        [ppt]="1M"
        [pptx]="1M"
    )

    # If user provided a config string, parse and override/add to the map
    if [[ -n "$config_str" ]]; then
        echo "[+] User config provided: '$config_str'. Overriding defaults."
        IFS=',' read -r -a pairs <<< "$config_str"
        for pair in "${pairs[@]}"; do
            IFS=':' read -r ext size <<< "$pair"
            if [[ -n "$ext" && -n "$size" ]]; then
                # Convert ext to lowercase for consistency
                size_map[${ext,,}]=$size
            fi
        done
    else
        echo "[+] No user config. Using default size limits."
    fi

    echo "[+] Final size filters in use:"
    for ext in "${!size_map[@]}"; do
        echo "[+]   - .$ext files larger than ${size_map[$ext]}"
    done

    # Find and move files, preserving directory structure
    for ext in "${!size_map[@]}"; do
        local size_limit=${size_map[$ext]}
        echo "[+] Moving .$ext files larger than $size_limit to $dest_dir"
        
        # Use find and a while loop to preserve directory structure
        find "$source_dir" -type f -iname "*.$ext" -size "+$size_limit" -print0 | while IFS= read -r -d $'\0' file; do
            # Get the relative path of the file from the source directory
            relative_path="${file#$source_dir/}"
            # Create the full destination path including the directory
            dest_path="$dest_dir/$relative_path"
            
            # Create the corresponding directory in the destination
            mkdir -p "$(dirname "$dest_path")"
            
            # Move the file
            mv "$file" "$dest_path"
        done
    done
    echo "[+] --------------------------------"
}

select_drive() {
    echo -e "\n--- Available Block Devices ---"
    lsblk -d -n -o NAME,SIZE,MODEL,TYPE | grep disk
    read -p "Enter device name (e.g., sdb): " DEV
    DISK="/dev/$DEV"
    
    if [ ! -b "$DISK" ]; then
        echo "Error: $DISK is not a valid block device."
        return 1
    fi

    # Append drive info to the info file, requires sudo
    (
        echo -e "\n--- Selected Drive Information ---"
        sudo lsblk -o NAME,SIZE,MODEL,TYPE,UUID,SERIAL "/dev/$DEV"
        echo "------------------------------------"
    ) >> "$INFO_FILE"

    DISK_SIZE=$(sudo blockdev --getsize64 "$DISK")
}

menu() {
    clear
    echo "====================================================="
    echo "           HDD RECOVERY TERMINAL UTILITY            "
    echo "====================================================="
    echo " Project Directory: $DRIVE_DIR"
    echo " Image Destination: $IMG_DEST"
    echo " Foremost Output:    $FOREMOST_OUT"
    [[ -n "$INPUT_FILE" ]] && echo " Pre-selected File:  $INPUT_FILE"
    echo "-----------------------------------------------------"
    echo "1) Create Compressed Image (dd + pv + gzip)"
    echo "2) Rescue Failing Drive (ddrescue)"
    echo "3) Scrape Physical Drive (foremost)"
    echo "4) Scrape Existing Image (foremost)"
    echo "5) One-Pass: Image & Scrape (dd + tee + foremost)"
    echo "------------------- POST-PROCESSING -------------------"
    echo "7) Filter Files by Size (interactive)"
    echo "8) Check Files for Corruption (interactive)"
    echo "9) Exit"
    echo "-----------------------------------------------------"
    read -p "Choose an option: " CHOICE
}

case_logic() {
    case $CHOICE in
        1)
            select_drive && {
                FILENAME="$IMG_DEST/recovery_$(date +%Y%m%d_%H%M).img.gz"
                sudo dd if="$DISK" conv=noerror,sync status=none | pv -s "$DISK_SIZE" | gzip > "$FILENAME"
                echo "Done. Saved to $FILENAME"
            }
            ;;
        2)
            select_drive && {
                sudo ddrescue -d -r3 "$DISK" "$IMG_DEST/rescue.img" "$IMG_DEST/rescue.log"
            }
            ;;
        3)
            select_drive && {
                sudo foremost -v -T -i "$DISK" -o "$FOREMOST_OUT"
            }
            ;;
        4)
            # If no file was passed via -f, look in the IMG_DEST folder
            if [[ -z "$INPUT_FILE" ]]; then
                echo "Looking for images in $IMG_DEST..."
                ls "$IMG_DEST" | grep -E "\.(img|gz|zip)$"
                read -e -p "Enter filename (or full path): " MANUAL_FILE
                # Check if user entered a relative path that exists in IMG_DEST
                if [[ -f "$IMG_DEST/$MANUAL_FILE" ]]; then
                    PROC_FILE="$IMG_DEST/$MANUAL_FILE"
                else
                    PROC_FILE="$MANUAL_FILE"
                fi
            else
                PROC_FILE="$INPUT_FILE"
            fi

            if [[ -f "$PROC_FILE" ]]; then
                sudo foremost -v -T -i "$PROC_FILE" -o "$FOREMOST_OUT"
            else
                echo "Error: File $PROC_FILE not found."
            fi
            ;;
        5)
            select_drive && {
                FILENAME="$IMG_DEST/recovery_$(date +%Y%m%d_%H%M).img.gz"
                sudo dd if="$DISK" conv=noerror,sync status=none | pv -s "$DISK_SIZE" | \
                tee >(gzip > "$FILENAME") | sudo foremost -i /dev/stdin -o "$FOREMOST_OUT"
            }
            ;;
        7)
            local source_folder
            source_folder=$(select_folder_interactive "Select a folder to filter for large files:")
            if [ $? -eq 0 ] && [[ -n "$source_folder" ]]; then
                local dest_folder="${source_folder}_nottiny"
                filter_by_size "$source_folder" "$dest_folder" "$SIZE_CONFIG"
            fi
            ;;
        8)
            local source_folder
            source_folder=$(select_folder_interactive "Select a folder to check for corruption:")
            if [ $? -eq 0 ] && [[ -n "$source_folder" ]]; then
                local dest_folder="${source_folder}_uncorrupted"
                check_and_move_uncorrupted "$source_folder" "$dest_folder"
            fi
            ;;
        9) exit 0 ;;
    esac
}

while true; do
    menu
    case_logic
    
    echo "-----------------------------------------------------"
    read -p "Press enter to return to menu..."
done
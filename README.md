# HDD Rescue Terminal Utility

A command-line utility to assist in recovering data from failing or damaged hard drives. This script provides a menu-driven interface to several powerful Linux data recovery tools.

## Features

- **Multiple Recovery Modes**: Choose between several methods for imaging and data recovery.
  - **`dd`**: Standard block-by-block disk imaging.
  - **`ddrescue`**: Advanced tool for recovering data from drives with read errors.
  - **`foremost`**: Recovers files based on their headers, footers, and internal data structures (file carving).
- **Simultaneous Operations**: Image a drive and run `foremost` on the data stream in a single pass.
- **Post-Processing**:
  - **Filter by Size**: Automatically move files larger than a specified size to a separate directory for easier sorting.
  - **Corruption Check**: Validate the integrity of recovered files (images, videos, documents, etc.) and move the good ones to a separate folder.
- **Flexible**: Run in interactive menu mode or specify options via the command line.
- **Logging**: Saves information about the recovery session to a text file.

## Dependencies

This script relies on several external tools. Please ensure they are installed on your system before running.

**Core Tools:**
- `lsblk` / `blockdev`
- `dd`
- `pv` (Pipe Viewer)
- `gzip`
- `ddrescue`
- `foremost`
- `nproc`

**For Corruption Check (`-k` flag):**
- `identify` (from `imagemagick`)
- `ffmpeg`
- `pdfinfo` (from `poppler-utils`)
- `unzip`
- `unrar`

You can typically install these on a Debian/Ubuntu system with:
```bash
sudo apt-get update
sudo apt-get install util-linux coreutils pv gzip ddrescue foremost nproc imagemagick ffmpeg poppler-utils unzip unrar
```

## WARNING

**This script can be dangerous.** Working with disk recovery tools can lead to permanent data loss if used incorrectly. 
- **ALWAYS** double-check your source and destination drives.
- **NEVER** write to the drive you are trying to recover data from.
- It is highly recommended to work with a write-blocker if possible.
- This script must be run with `sudo` for most operations.

## Usage

1.  Make the script executable:
    ```bash
    chmod +x hddrescue.sh
    ```
2.  Run the script with `sudo`:
    ```bash
    sudo ./hddrescue.sh
    ```

This will launch an interactive menu.

### Command Line Options

You can also run the script with options to customize its behavior.

```
Usage: ./hddrescue.sh [-d drive_dir] [-i image_destination_dir] [-o foremost_output_dir] [-f input_file] [-s size_config] [-k]

  -d : Main directory for all output files (Default: ./drive)
  -i : Directory to save .img/.img.gz files (Default: <drive_dir>/images)
  -o : Directory for foremost recovered files (Default: <drive_dir>/foremost_results)
  -f : Path to an existing image file to process (for Option 4)
  -s : Size configuration for filtering, e.g., 'jpg:100k,png:1M'
  -k : Flag to run the corruption check
```

### Menu Options

1.  **Create Compressed Image (dd + pv + gzip)**: Creates a `.img.gz` file from the source drive. Good for healthy drives.
2.  **Rescue Failing Drive (ddrescue)**: The recommended option for drives with read errors. `ddrescue` will try multiple times to read bad sectors.
3.  **Scrape Physical Drive (foremost)**: Runs `foremost` directly on a block device to recover files without saving an intermediate image.
4.  **Scrape Existing Image (foremost)**: Runs `foremost` on a previously created disk image file (`.img`, `.img.gz`, etc.).
5.  **One-Pass: Image & Scrape (dd + tee + foremost)**: An efficient method that creates a compressed disk image while simultaneously running `foremost` on the data stream.
6.  **Filter Files by Size (interactive)**: After running `foremost`, this option lets you move files that are likely too large or too small to be valid. You can provide your own size limits with the `-s` flag.
7.  **Check Files for Corruption (interactive)**: After recovery, this powerful option will test the integrity of recovered files and move the uncorrupted ones to a new directory for easier review.

## Contributing

Pull requests are welcome. For major changes, please open an issue first to discuss what you would like to change.

## License

[MIT](https://choosealicense.com/licenses/mit/)

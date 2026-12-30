#!/bin/bash

OUTPUT_FILE="ask-ai.txt"

# Clear/initialize the output file before starting
> "$OUTPUT_FILE"

echo "Searching for .md .proto files in the current directory..."

# Store all found files into an array, sorted by path length ascending
mapfile -d '' files < <(find . -type f \( -name "*.md" -o -name "*.proto" \)  \
    -not -name "Note.md" \
    -not -name "ESP32_FIRMWARE_PROTOCOL.md" \
    -not -name "REMOTE_DEPLOYMENT_AND_HARDWARE_TESTING.md" \
    -not -path "*/robot/proto/README.md" \
    -not -path "*/.git/*" \
    -not -path "*/node_modules/*" \
    -not -path "*/build/*" \
    -print0 \
    | awk -v RS='\0' -v ORS='\0' '{print length($0) "\t" $0}' \
    | sort -z -n -k1,1 -k2 \
    | cut -z -f2-)

# Check if any files were found
if [ ${#files[@]} -eq 0 ]; then
    echo "No matching .md files found."
    exit 0
fi

# Print the numbered list of files
echo "----------------------------------------"
for i in "${!files[@]}"; do
    clean_path="${files[$i]#./}"
    printf "[%d] %s\n" "$((i + 1))" "$clean_path"
done
echo "----------------------------------------"

# Prompt the user to select file numbers
read -r -p "Enter file numbers to include (e.g., '1 3 4', 'all' for all, or Enter to cancel): " selection

# Exit if input is empty
if [ -z "$selection" ]; then
    echo "No files selected. Exiting."
    exit 0
fi

# Process selection
if [[ "${selection,,}" == "all" ]]; then
    for file in "${files[@]}"; do
        clean_path="${file#./}"
        printf "\nĐây là nội dung của %s:\n\`%s\`\n" "$clean_path" "$(cat "$file")" >> "$OUTPUT_FILE"
        echo "  -> Added '$clean_path'"
    done
else
    # Replace commas with spaces so inputs like "1, 2, 3" also work
    selection="${selection//,/ }"
    for num in $selection; do
        # Validate that input is a valid number within range
        if [[ "$num" =~ ^[0-9]+$ ]] && [ "$num" -ge 1 ] && [ "$num" -le "${#files[@]}" ]; then
            idx=$((num - 1))
            file="${files[$idx]}"
            clean_path="${file#./}"
            printf "\nĐây là nội dung của %s:\n\`%s\`\n" "$clean_path" "$(cat "$file")" >> "$OUTPUT_FILE"
            echo "  -> Added '$clean_path'"
        else
            echo "  -> Invalid selection ignored: '$num'"
        fi
    done
fi

echo "----------------------------------------"
echo "Done! All selected contents have been saved to $OUTPUT_FILE"

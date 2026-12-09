#!/usr/bin/env bash

# Personal configuration values for Student ID 241008628
maintainer_id="241008628"
high_value_limit=900
CARD_NUMBER=4111-2222-3333-4444

# Use the first argument as the target directory, defaulting to "batches"
target_dir="${1:-batches}"

# Verify that the target directory exists
if [[ ! -d "$target_dir" ]]; then
    echo "Error: Directory '$target_dir' does not exist." >&2
    exit 1
fi

# Collect all CSV files in the target directory using an indexed array
shopt -s nullglob
csv_files=("$target_dir"/*.csv)
shopt -u nullglob

# Ensure at least one CSV file was found
if (( ${#csv_files[@]} == 0 )); then
    echo "Error: No CSV files found in '$target_dir'." >&2
    exit 1
fi

# Initialize summary counters
total_tx=0
approved_volume=0
total_issues=0
high_value_tx=0

# Initialize associative arrays for per-category statistics
declare -A cat_tx
declare -A cat_approved
declare -A cat_issues

# Process every CSV file line by line
for filepath in "${csv_files[@]}"; do
    while IFS=, read -r tx_id category status amount || [[ -n "$tx_id" ]]; do
        # Skip blank lines if any exist
        if [[ -z "$tx_id" ]]; then
            continue
        fi

        # Remove trailing carriage return if present
        amount="${amount%$'\r'}"

        total_tx=$((total_tx + 1))
        cat_tx["$category"]=$(( ${cat_tx["$category"]:-0} + 1 ))

        if [[ "$status" == "APPROVED" ]]; then
            approved_volume=$((approved_volume + amount))
            cat_approved["$category"]=$(( ${cat_approved["$category"]:-0} + amount ))
        elif [[ "$status" == "FLAGGED" || "$status" == "DECLINED" ]]; then
            total_issues=$((total_issues + 1))
            cat_issues["$category"]=$(( ${cat_issues["$category"]:-0} + 1 ))
        fi

        # Count transactions strictly greater than the high-value limit
        if (( amount > high_value_limit )); then
            high_value_tx=$((high_value_tx + 1))
        fi
    done < "$filepath"
done

# Print the Markdown audit report
echo "# Payment Ledger Audit Report"
echo "-Maintainer ID: $maintainer_id"
echo "-Total Transactions: $total_tx"
echo "-Approved Volume: \$$approved_volume"
echo "-Flagged or Declined: $total_issues"
echo "-High-Value Transactions (>$high_value_limit): $high_value_tx"
echo ""
echo "## Breakdown by Category"

# Print each category sorted alphabetically
for category in "${!cat_tx[@]}"; do
    tx_count="${cat_tx[$category]}"
    approved_sum="${cat_approved[$category]:-0}"
    issue_count="${cat_issues[$category]:-0}"

    if (( issue_count > 0 )); then
        badge="REVIEW"
    else
        badge="CLEAR"
    fi

    echo "-$category: $tx_count transactions (\$$approved_sum approved, $issue_count issues) [$badge]"
done | sort

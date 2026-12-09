#!/usr/bin/env bash

# Global failure counter updated by each phase
failures=0

# Phase 1: Verify required directories and files exist
check_structure() {
    echo "=== Phase 1: Structure Check ==="
    local dirs=("batches" "scripts" "tests/sample_batches")
    local dir

    for dir in "${dirs[@]}"; do
        if [[ ! -d "$dir" ]]; then
            echo "[FAIL] Missing required directory: $dir" >&2
            failures=$((failures + 1))
        else
            echo "[PASS] Directory exists: $dir"
        fi
    done

    if [[ ! -f "tests/expected_output.txt" ]]; then
        echo "[FAIL] Missing required file: tests/expected_output.txt" >&2
        failures=$((failures + 1))
    else
        echo "[PASS] File exists: tests/expected_output.txt"
    fi
}

# Phase 2: Verify shebang, execute permission, and Bash syntax for all scripts
check_scripts() {
    echo "=== Phase 2: Script Hygiene & Syntax ==="
    shopt -s nullglob
    local scripts=(scripts/*.sh)
    shopt -u nullglob
    local script
    local first_line

    if (( ${#scripts[@]} == 0 )); then
        echo "[FAIL] No shell scripts found in scripts/." >&2
        failures=$((failures + 1))
        return
    fi

    for script in "${scripts[@]}"; do
        IFS= read -r first_line < "$script"
        if [[ "$first_line" != "#!/usr/bin/env bash" && "$first_line" != "#!/bin/bash" ]]; then
            echo "[FAIL] Invalid or missing shebang in $script: '$first_line'" >&2
            failures=$((failures + 1))
        else
            echo "[PASS] Valid shebang in $script"
        fi

        if [[ ! -x "$script" ]]; then
            echo "[FAIL] Script is not executable: $script" >&2
            failures=$((failures + 1))
        else
            echo "[PASS] Script is executable: $script"
        fi

        if ! bash -n "$script"; then
            echo "[FAIL] Syntax error in $script" >&2
            failures=$((failures + 1))
        else
            echo "[PASS] Syntax check passed: $script"
        fi
    done
}

# Phase 3: Scan batches/ and scripts/ for hardcoded secrets
check_secrets() {
    echo "=== Phase 3: Secret Scan ==="
    if grep -rnE --exclude="check_ledger.sh" "(CARD_NUMBER=|CVV=|SECRET_KEY=)" batches/ scripts/; then
        echo "[FAIL] Potential hardcoded secret detected in batches/ or scripts/." >&2
        failures=$((failures + 1))
    else
        echo "[PASS] No hardcoded secrets found."
    fi
}

# Phase 4: Validate schema and values of every CSV file in batches/
check_batches() {
    echo "=== Phase 4: CSV Schema Validation ==="
    shopt -s nullglob
    local batch_files=(batches/*.csv)
    shopt -u nullglob
    local csv_file
    local line
    local line_num
    local tx_id category status amount extra
    local file_has_error

    if (( ${#batch_files[@]} == 0 )); then
        echo "[FAIL] No CSV files found in batches/." >&2
        failures=$((failures + 1))
        return
    fi

    for csv_file in "${batch_files[@]}"; do
        if [[ ! -s "$csv_file" ]]; then
            echo "[FAIL] CSV file is empty: $csv_file" >&2
            failures=$((failures + 1))
            continue
        fi

        line_num=0
        file_has_error=0
        while IFS= read -r line || [[ -n "$line" ]]; do
            line_num=$((line_num + 1))
            IFS=, read -r tx_id category status amount extra <<< "$line"

            # Verify exactly 4 non-empty columns and no trailing comma
            if [[ -z "$tx_id" || -z "$category" || -n "$extra" || "$line" == *, ]]; then
                echo "[FAIL] $csv_file line $line_num: Invalid column count or empty field -> '$line'" >&2
                failures=$((failures + 1))
                file_has_error=1
                continue
            fi

            # Verify allowed transaction status
            if [[ ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
                echo "[FAIL] $csv_file line $line_num: Invalid status '$status' (expected APPROVED, DECLINED, or FLAGGED)" >&2
                failures=$((failures + 1))
                file_has_error=1
            fi

            # Verify positive integer amount
            if [[ ! "$amount" =~ ^[0-9]+$ ]] || (( amount <= 0 )); then
                echo "[FAIL] $csv_file line $line_num: Invalid amount '$amount' (must be a positive integer)" >&2
                failures=$((failures + 1))
                file_has_error=1
            fi
        done < "$csv_file"

        if (( file_has_error == 0 )); then
            echo "[PASS] Schema valid: $csv_file"
        fi
    done
}

# Phase 5: Compare generated sample report against expected_output.txt
check_functional_test() {
    echo "=== Phase 5: Automated Functional Test ==="
    if diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt; then
        echo "[PASS] Output matches tests/expected_output.txt."
    else
        echo "[FAIL] Output differs from tests/expected_output.txt." >&2
        failures=$((failures + 1))
    fi
}

# Execute all 5 quality gate phases
check_structure
check_scripts
check_secrets
check_batches
check_functional_test

echo ""
if (( failures == 0 )); then
    echo "RESULT: ALL CHECKS PASSED!"
    exit 0
else
    echo "RESULT: $failures CHECK(S) FAILED!" >&2
    exit 1
fi

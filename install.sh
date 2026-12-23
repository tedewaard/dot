#!/usr/bin/env bash
#
# Dotfiles Installation Script
#
# Usage:
#   ./install.sh              # Run installation
#
# Features:
#   - Automatically backs up existing files with .bak suffix
#   - Creates necessary directories
#   - Installs TPM (Tmux Plugin Manager)
#   - Idempotent (safe to run multiple times)
#
# Symlink Mappings:
#   Home Directory:
#     .bashrc, .zshrc, .profile, .tmux.conf, .xinitrc, .xprofile
#
#   ~/.config/:
#     nvim/, helix/, awesome/ (from awesomewm/), tmux-sessionizer/
#     herdr/config.toml (single file, dir left writable for runtime state)
#     mcp/mcp.json (single file, dir left writable for runtime state)
#     rex/init.lua (single file)
#     sbx/entra-ppt.json -> sbx-mcp/entra-ppt.json (OAuth metadata for sbx mcp add)
#
#   ~/.local/bin/:
#     sbx/pisbx -> pisbx (open Pi in a Docker Sandbox)
#
#   ~/.pi/agent/:
#     pi/settings.json, pi/extensions/ (dir stays writable for pi's runtime
#     state: auth.json, sessions/, bin/, models-store.json, etc.)
#
#   ~/.gemini/:
#     agy/mcp_config.json -> ~/.gemini/config/mcp_config.json
#     agy/hooks.json      -> ~/.gemini/config/hooks.json
#     agy/hooks/          -> ~/.gemini/config/hooks
#     agy/settings.json   -> ~/.gemini/antigravity-cli/settings.json
#     (dirs stay writable for agy runtime state: auth, brain, logs, plugins)
#
#   Global agent instructions (shared across AI harnesses):
#     agents/AGENTS.md -> ~/.pi/agent/AGENTS.md (pi)
#     agents/AGENTS.md -> ~/.claude/CLAUDE.md   (Claude Code)
#     agents/AGENTS.md -> ~/.gemini/AGENTS.md   (Antigravity)
#
#   Agent skills (shared across AI harnesses, Agent Skills standard):
#     skills/ -> ~/.agents/skills (pi, Antigravity, standard location)
#     skills/ -> ~/.claude/skills (Claude Code)
#

# ============================================================================
# CONFIGURATION
# ============================================================================
set -euo pipefail  # Exit on error, undefined vars, pipe failures

# Script metadata
readonly SCRIPT_VERSION="1.0.0"
readonly SCRIPT_NAME="$(basename "$0")"

# Determine dotfiles directory (location of this script)
readonly DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Color codes for pretty output
readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly YELLOW='\033[1;33m'
readonly BLUE='\033[0;34m'
readonly BOLD='\033[1m'
readonly NC='\033[0m' # No Color

# Files to symlink to home directory
readonly HOME_FILES=(
    ".bashrc"
    ".zshrc"
    ".profile"
    ".tmux.conf"
    ".xinitrc"
    ".xprofile"
)

# Directories to symlink to ~/.config
# Parallel arrays (avoids associative arrays, which require Bash 4+;
# macOS ships Bash 3.2 by default).
readonly CONFIG_DIR_SOURCES=(
    "nvim"
    "helix"
    "awesomewm"
    "tmux-sessionizer"
)
readonly CONFIG_DIR_TARGETS=(
    "nvim"
    "helix"
    "awesome"
    "tmux-sessionizer"
)

# Individual files to symlink into ~/.config subdirectories.
# Use this (instead of CONFIG_DIR_*) when only a single file should be linked
# and the parent directory must stay a real directory the app can write to.
# Parallel arrays: source path (relative to DOTFILES_DIR) and target path
# (relative to ~/.config).
readonly CONFIG_FILE_SOURCES=(
    "herdr/config.toml"
    "mcp/mcp.json"
    "rex/init.lua"
    "sbx/entra-ppt.json"
)
readonly CONFIG_FILE_TARGETS=(
    "herdr/config.toml"
    "mcp/mcp.json"
    "rex/init.lua"
    "sbx-mcp/entra-ppt.json"
)

# Scripts to symlink into ~/.local/bin.
# Parallel arrays: source path (relative to DOTFILES_DIR) and command name.
readonly BIN_SOURCES=(
    "sbx/pisbx"
)
readonly BIN_TARGETS=(
    "pisbx"
)

# Files/dirs to symlink into ~/.pi/agent (pi coding agent).
# Only hand-written config goes here -- never auth.json, sessions/, bin/,
# npm/, models-store.json, or trust.json (secrets / machine-local state).
# Parallel arrays: source path (relative to DOTFILES_DIR) and target path
# (relative to ~/.pi/agent). Entries may be files or directories.
readonly PI_SOURCES=(
    "pi/settings.json"
    "pi/extensions"
)
readonly PI_TARGETS=(
    "settings.json"
    "extensions"
)

# Files/dirs to symlink into ~/.gemini (Antigravity / agy CLI).
# Only hand-written config goes here -- parent dirs stay real directories so
# agy can write runtime state (auth, brain, logs, conversations, plugins).
# Parallel arrays: source path (relative to DOTFILES_DIR) and target path
# (relative to ~/.gemini). Entries may be files or directories.
readonly AGY_SOURCES=(
    "agy/mcp_config.json"
    "agy/hooks.json"
    "agy/hooks"
    "agy/settings.json"
)
readonly AGY_TARGETS=(
    "config/mcp_config.json"
    "config/hooks.json"
    "config/hooks"
    "antigravity-cli/settings.json"
)

# Agent skills: one canonical, harness-neutral skills directory symlinked into
# each AI harness's discovery location. Targets are relative to $HOME.
# Parent dirs (e.g. ~/.claude) stay real directories for harness runtime state.
readonly SKILLS_SOURCE="skills"
readonly SKILLS_TARGETS=(
    ".agents/skills"
    ".claude/skills"
)

# Global agent instructions: one harness-neutral file symlinked into each
# harness's user-level instructions location. Targets are relative to $HOME.
# Machine-specific details (e.g. which beads database) come from env vars set
# in the shell rc, so the same file works on work and personal machines.
readonly AGENTS_SOURCE="agents/AGENTS.md"
readonly AGENTS_TARGETS=(
    ".pi/agent/AGENTS.md"
    ".claude/CLAUDE.md"
    ".gemini/AGENTS.md"
)

# TPM repository URL
readonly TPM_REPO="https://github.com/tmux-plugins/tpm"
readonly TPM_DIR="$HOME/.tmux/plugins/tpm"

# Track operations for summary
declare -i SYMLINKS_CREATED=0
declare -i SYMLINKS_SKIPPED=0
declare -i BACKUPS_CREATED=0

# ============================================================================
# UTILITY FUNCTIONS
# ============================================================================

print_header() {
    local message="$1"
    echo -e "\n${BOLD}${BLUE}==>${NC} ${BOLD}${message}${NC}"
}

print_success() {
    local message="$1"
    echo -e "${GREEN}  ✓${NC} ${message}"
}

print_error() {
    local message="$1"
    echo -e "${RED}  ✗${NC} ${message}" >&2
}

print_info() {
    local message="$1"
    echo -e "${BLUE}  →${NC} ${message}"
}

print_warning() {
    local message="$1"
    echo -e "${YELLOW}  !${NC} ${message}"
}

# ============================================================================
# CORE FUNCTIONS
# ============================================================================

# Backup existing file or directory with timestamp
backup_path() {
    local target="$1"

    # Check if target exists (file, directory, or symlink)
    if [ -e "$target" ] || [ -L "$target" ]; then
        local backup="${target}.bak.$(date +%Y%m%d_%H%M%S)"

        if mv "$target" "$backup"; then
            print_success "Backed up: $target → $(basename "$backup")"
            ((BACKUPS_CREATED++)) || true
            return 0
        else
            print_error "Failed to backup: $target"
            return 1
        fi
    fi

    return 0
}

# Create symlink with safety checks
create_symlink() {
    local source="$1"
    local target="$2"
    local target_name="${target/#$HOME/\~}"  # Replace home with ~ for display

    # Verify source exists
    if [ ! -e "$source" ]; then
        print_error "Source does not exist: $source"
        return 1
    fi

    # Check if already correctly symlinked (idempotent check)
    if [ -L "$target" ]; then
        local current_target
        current_target="$(readlink -f "$target")"
        local expected_target
        expected_target="$(readlink -f "$source")"

        if [ "$current_target" = "$expected_target" ]; then
            print_info "Already symlinked: $target_name"
            ((SYMLINKS_SKIPPED++)) || true
            return 0
        else
            print_warning "Symlink exists but points to wrong location: $target_name"
            backup_path "$target" || return 1
        fi
    elif [ -e "$target" ]; then
        # Target exists but is not a symlink - back it up
        backup_path "$target" || return 1
    fi

    # Create the symlink
    if ln -s "$source" "$target"; then
        print_success "Symlinked: $target_name → $source"
        ((SYMLINKS_CREATED++)) || true
        return 0
    else
        print_error "Failed to create symlink: $target_name"
        return 1
    fi
}

# Ensure directory exists
ensure_directory() {
    local dir="$1"

    if [ ! -d "$dir" ]; then
        if mkdir -p "$dir"; then
            print_success "Created directory: ${dir/#$HOME/\~}"
            return 0
        else
            print_error "Failed to create directory: $dir"
            return 1
        fi
    fi

    return 0
}

# Validate that dotfiles directory has expected structure
validate_environment() {
    print_header "Validating Environment"

    local all_valid=true

    # Check that we're in the dotfiles directory
    if [ ! -f "$DOTFILES_DIR/.bashrc" ]; then
        print_error "Cannot find .bashrc in $DOTFILES_DIR"
        print_error "Please run this script from the dotfiles directory"
        all_valid=false
    fi

    # Check for expected files
    for file in "${HOME_FILES[@]}"; do
        if [ ! -f "$DOTFILES_DIR/$file" ]; then
            print_warning "Expected file not found: $file"
        fi
    done

    # Check for expected directories
    for source_dir in "${CONFIG_DIR_SOURCES[@]}"; do
        if [ ! -d "$DOTFILES_DIR/$source_dir" ]; then
            print_warning "Expected directory not found: $source_dir"
        fi
    done

    # Check for expected config files
    for source_file in "${CONFIG_FILE_SOURCES[@]}"; do
        if [ ! -f "$DOTFILES_DIR/$source_file" ]; then
            print_warning "Expected file not found: $source_file"
        fi
    done

    if [ "$all_valid" = false ]; then
        return 1
    fi

    print_success "Environment validation passed"
    return 0
}

# Symlink files to home directory
symlink_home_files() {
    print_header "Symlinking Home Directory Files"

    for file in "${HOME_FILES[@]}"; do
        local source="$DOTFILES_DIR/$file"
        local target="$HOME/$file"

        if [ -f "$source" ]; then
            create_symlink "$source" "$target"
        else
            print_warning "Skipping missing file: $file"
        fi
    done
}

# Symlink directories to ~/.config
symlink_config_directories() {
    print_header "Symlinking Config Directories"

    # Ensure ~/.config exists
    ensure_directory "$HOME/.config"

    local i
    for i in "${!CONFIG_DIR_SOURCES[@]}"; do
        local source_dir="${CONFIG_DIR_SOURCES[$i]}"
        local target_name="${CONFIG_DIR_TARGETS[$i]}"
        local source="$DOTFILES_DIR/$source_dir"
        local target="$HOME/.config/$target_name"

        if [ -d "$source" ]; then
            create_symlink "$source" "$target"
        else
            print_warning "Skipping missing directory: $source_dir"
        fi
    done
}

# Symlink individual files into ~/.config subdirectories
symlink_config_files() {
    print_header "Symlinking Config Files"

    # Ensure ~/.config exists
    ensure_directory "$HOME/.config"

    local i
    for i in "${!CONFIG_FILE_SOURCES[@]}"; do
        local source_file="${CONFIG_FILE_SOURCES[$i]}"
        local target_rel="${CONFIG_FILE_TARGETS[$i]}"
        local source="$DOTFILES_DIR/$source_file"
        local target="$HOME/.config/$target_rel"

        if [ -f "$source" ]; then
            # Make sure the parent directory exists (e.g. ~/.config/herdr).
            # It stays a real directory so the app can write runtime state there.
            ensure_directory "$(dirname "$target")"
            create_symlink "$source" "$target"
        else
            print_warning "Skipping missing file: $source_file"
        fi
    done
}

# Symlink scripts into ~/.local/bin
symlink_bin_files() {
    print_header "Symlinking Scripts"

    ensure_directory "$HOME/.local/bin"

    local i
    for i in "${!BIN_SOURCES[@]}"; do
        local source="$DOTFILES_DIR/${BIN_SOURCES[$i]}"
        local target="$HOME/.local/bin/${BIN_TARGETS[$i]}"

        if [ -f "$source" ]; then
            create_symlink "$source" "$target"
        else
            print_warning "Skipping missing script: ${BIN_SOURCES[$i]}"
        fi
    done
}

# Symlink pi coding agent config into ~/.pi/agent
symlink_pi_files() {
    print_header "Symlinking Pi Agent Config"

    # Parent dir stays a real directory so pi can write runtime state there.
    ensure_directory "$HOME/.pi/agent"

    local i
    for i in "${!PI_SOURCES[@]}"; do
        local source="$DOTFILES_DIR/${PI_SOURCES[$i]}"
        local target="$HOME/.pi/agent/${PI_TARGETS[$i]}"

        if [ -e "$source" ]; then
            ensure_directory "$(dirname "$target")"
            create_symlink "$source" "$target"
        else
            print_warning "Skipping missing pi config: ${PI_SOURCES[$i]}"
        fi
    done
}

# Symlink Antigravity (agy) config into ~/.gemini
symlink_agy_files() {
    print_header "Symlinking Antigravity (agy) Config"

    # Parent dirs stay real directories so agy can write runtime state there.
    ensure_directory "$HOME/.gemini"

    local i
    for i in "${!AGY_SOURCES[@]}"; do
        local source="$DOTFILES_DIR/${AGY_SOURCES[$i]}"
        local target="$HOME/.gemini/${AGY_TARGETS[$i]}"

        if [ -e "$source" ]; then
            ensure_directory "$(dirname "$target")"
            create_symlink "$source" "$target"
        else
            print_warning "Skipping missing agy config: ${AGY_SOURCES[$i]}"
        fi
    done
}

# Symlink the shared agent skills directory into each harness location
symlink_skills() {
    print_header "Symlinking Agent Skills"

    local source="$DOTFILES_DIR/$SKILLS_SOURCE"

    if [ ! -d "$source" ]; then
        print_warning "Skipping missing skills directory: $SKILLS_SOURCE"
        return 0
    fi

    local target_rel
    for target_rel in "${SKILLS_TARGETS[@]}"; do
        local target="$HOME/$target_rel"
        ensure_directory "$(dirname "$target")"
        create_symlink "$source" "$target"
    done
}

# Symlink the shared agent instructions file into each harness location
symlink_agents_file() {
    print_header "Symlinking Agent Instructions"

    local source="$DOTFILES_DIR/$AGENTS_SOURCE"

    if [ ! -f "$source" ]; then
        print_warning "Skipping missing agent instructions: $AGENTS_SOURCE"
        return 0
    fi

    local target_rel
    for target_rel in "${AGENTS_TARGETS[@]}"; do
        local target="$HOME/$target_rel"
        ensure_directory "$(dirname "$target")"
        create_symlink "$source" "$target"
    done
}

# Install Tmux Plugin Manager
install_tpm() {
    print_header "Installing Tmux Plugin Manager (TPM)"

    if [ -d "$TPM_DIR/.git" ]; then
        print_info "TPM already installed at $TPM_DIR"
        return 0
    fi

    if [ -e "$TPM_DIR" ]; then
        print_warning "Directory exists but is not a git repository: $TPM_DIR"
        backup_path "$TPM_DIR" || return 1
    fi

    # Create parent directory if needed
    ensure_directory "$(dirname "$TPM_DIR")"

    print_info "Cloning TPM from $TPM_REPO..."
    if git clone "$TPM_REPO" "$TPM_DIR" >/dev/null 2>&1; then
        print_success "TPM installed successfully"
        return 0
    else
        print_error "Failed to clone TPM repository"
        print_info "You can manually install TPM with: git clone $TPM_REPO $TPM_DIR"
        return 1
    fi
}

# Verify all expected symlinks are in place
verify_installation() {
    print_header "Verifying Installation"

    local all_valid=true
    local checked=0
    local valid=0

    # Check home files
    for file in "${HOME_FILES[@]}"; do
        local source="$DOTFILES_DIR/$file"
        local target="$HOME/$file"

        if [ ! -f "$source" ]; then
            continue  # Skip files that don't exist in source
        fi

        ((checked++)) || true

        if [ -L "$target" ]; then
            local current_target
            current_target="$(readlink -f "$target")"
            local expected_target
            expected_target="$(readlink -f "$source")"

            if [ "$current_target" = "$expected_target" ]; then
                ((valid++)) || true
            else
                print_error "Invalid symlink: ${target/#$HOME/\~}"
                all_valid=false
            fi
        else
            print_error "Not a symlink: ${target/#$HOME/\~}"
            all_valid=false
        fi
    done

    # Check config directories
    local i
    for i in "${!CONFIG_DIR_SOURCES[@]}"; do
        local source_dir="${CONFIG_DIR_SOURCES[$i]}"
        local target_name="${CONFIG_DIR_TARGETS[$i]}"
        local source="$DOTFILES_DIR/$source_dir"
        local target="$HOME/.config/$target_name"

        if [ ! -d "$source" ]; then
            continue  # Skip directories that don't exist in source
        fi

        ((checked++)) || true

        if [ -L "$target" ]; then
            local current_target
            current_target="$(readlink -f "$target")"
            local expected_target
            expected_target="$(readlink -f "$source")"

            if [ "$current_target" = "$expected_target" ]; then
                ((valid++)) || true
            else
                print_error "Invalid symlink: ${target/#$HOME/\~}"
                all_valid=false
            fi
        else
            print_error "Not a symlink: ${target/#$HOME/\~}"
            all_valid=false
        fi
    done

    # Check config files
    for i in "${!CONFIG_FILE_SOURCES[@]}"; do
        local source_file="${CONFIG_FILE_SOURCES[$i]}"
        local target_rel="${CONFIG_FILE_TARGETS[$i]}"
        local source="$DOTFILES_DIR/$source_file"
        local target="$HOME/.config/$target_rel"

        if [ ! -f "$source" ]; then
            continue  # Skip files that don't exist in source
        fi

        ((checked++)) || true

        if [ -L "$target" ]; then
            local current_target
            current_target="$(readlink -f "$target")"
            local expected_target
            expected_target="$(readlink -f "$source")"

            if [ "$current_target" = "$expected_target" ]; then
                ((valid++)) || true
            else
                print_error "Invalid symlink: ${target/#$HOME/\~}"
                all_valid=false
            fi
        else
            print_error "Not a symlink: ${target/#$HOME/\~}"
            all_valid=false
        fi
    done

    # Check skills symlinks
    if [ -d "$DOTFILES_DIR/$SKILLS_SOURCE" ]; then
        local target_rel
        for target_rel in "${SKILLS_TARGETS[@]}"; do
            local source="$DOTFILES_DIR/$SKILLS_SOURCE"
            local target="$HOME/$target_rel"

            ((checked++)) || true

            if [ -L "$target" ]; then
                local current_target
                current_target="$(readlink -f "$target")"
                local expected_target
                expected_target="$(readlink -f "$source")"

                if [ "$current_target" = "$expected_target" ]; then
                    ((valid++)) || true
                else
                    print_error "Invalid symlink: ${target/#$HOME/\~}"
                    all_valid=false
                fi
            else
                print_error "Not a symlink: ${target/#$HOME/\~}"
                all_valid=false
            fi
        done
    fi

    # Check agent instructions symlinks
    if [ -f "$DOTFILES_DIR/$AGENTS_SOURCE" ]; then
        local target_rel
        for target_rel in "${AGENTS_TARGETS[@]}"; do
            local source="$DOTFILES_DIR/$AGENTS_SOURCE"
            local target="$HOME/$target_rel"

            ((checked++)) || true

            if [ -L "$target" ]; then
                local current_target
                current_target="$(readlink -f "$target")"
                local expected_target
                expected_target="$(readlink -f "$source")"

                if [ "$current_target" = "$expected_target" ]; then
                    ((valid++)) || true
                else
                    print_error "Invalid symlink: ${target/#$HOME/\~}"
                    all_valid=false
                fi
            else
                print_error "Not a symlink: ${target/#$HOME/\~}"
                all_valid=false
            fi
        done
    fi

    # Check pi files
    for i in "${!PI_SOURCES[@]}"; do
        local source="$DOTFILES_DIR/${PI_SOURCES[$i]}"
        local target="$HOME/.pi/agent/${PI_TARGETS[$i]}"

        if [ ! -e "$source" ]; then
            continue  # Skip entries that don't exist in source
        fi

        ((checked++)) || true

        if [ -L "$target" ]; then
            local current_target
            current_target="$(readlink -f "$target")"
            local expected_target
            expected_target="$(readlink -f "$source")"

            if [ "$current_target" = "$expected_target" ]; then
                ((valid++)) || true
            else
                print_error "Invalid symlink: ${target/#$HOME/\~}"
                all_valid=false
            fi
        else
            print_error "Not a symlink: ${target/#$HOME/\~}"
            all_valid=false
        fi
    done

    # Check agy files
    for i in "${!AGY_SOURCES[@]}"; do
        local source="$DOTFILES_DIR/${AGY_SOURCES[$i]}"
        local target="$HOME/.gemini/${AGY_TARGETS[$i]}"

        if [ ! -e "$source" ]; then
            continue  # Skip entries that don't exist in source
        fi

        ((checked++)) || true

        if [ -L "$target" ]; then
            local current_target
            current_target="$(readlink -f "$target")"
            local expected_target
            expected_target="$(readlink -f "$source")"

            if [ "$current_target" = "$expected_target" ]; then
                ((valid++)) || true
            else
                print_error "Invalid symlink: ${target/#$HOME/\~}"
                all_valid=false
            fi
        else
            print_error "Not a symlink: ${target/#$HOME/\~}"
            all_valid=false
        fi
    done

    if [ "$all_valid" = true ]; then
        print_success "All $valid/$checked symlinks verified successfully"
        return 0
    else
        print_warning "Some symlinks are invalid ($valid/$checked verified)"
        return 1
    fi
}

# Print post-installation instructions
print_post_install_instructions() {
    print_header "Installation Complete!"

    echo -e "\n${BOLD}Summary:${NC}"
    echo -e "  Symlinks created: ${GREEN}$SYMLINKS_CREATED${NC}"
    echo -e "  Symlinks skipped (already correct): ${BLUE}$SYMLINKS_SKIPPED${NC}"
    echo -e "  Backups created: ${YELLOW}$BACKUPS_CREATED${NC}"

    echo -e "\n${BOLD}Next Steps:${NC}"
    echo -e "  ${BLUE}1.${NC} Reload your shell configuration:"
    echo -e "     ${YELLOW}source ~/.bashrc${NC} or ${YELLOW}source ~/.zshrc${NC}, or restart your terminal"
    echo -e ""
    echo -e "  ${BLUE}2.${NC} Install tmux plugins (if using tmux):"
    echo -e "     Open tmux and press ${YELLOW}Ctrl-A${NC} + ${YELLOW}I${NC} (capital i)"
    echo -e ""
    echo -e "  ${BLUE}3.${NC} Your dotfiles are now symlinked from:"
    echo -e "     ${YELLOW}$DOTFILES_DIR${NC}"
    echo -e ""

    if [ "$BACKUPS_CREATED" -gt 0 ]; then
        echo -e "${BOLD}Note:${NC} Your old configuration files have been backed up with ${YELLOW}.bak${NC} suffix"
        echo -e "      You can safely delete them once you've verified everything works."
        echo -e ""
    fi
}

# ============================================================================
# MAIN FUNCTION
# ============================================================================

main() {
    echo -e "${BOLD}${BLUE}"
    echo "╔═══════════════════════════════════════════╗"
    echo "║   Dotfiles Installation Script v$SCRIPT_VERSION   ║"
    echo "╔═══════════════════════════════════════════╝"
    echo -e "${NC}"

    print_info "Dotfiles directory: $DOTFILES_DIR"

    # Step 1: Validate environment
    if ! validate_environment; then
        print_error "Environment validation failed. Exiting."
        exit 1
    fi

    # Step 2: Symlink home files
    symlink_home_files

    # Step 3: Symlink config directories
    symlink_config_directories

    # Step 4: Symlink individual config files
    symlink_config_files

    # Step 5: Symlink pi agent config
    symlink_bin_files
    symlink_pi_files

    # Step 6: Symlink Antigravity (agy) config
    symlink_agy_files

    # Step 7: Symlink shared agent skills
    symlink_skills

    # Step 8: Symlink shared agent instructions
    symlink_agents_file

    # Step 9: Install TPM
    install_tpm

    # Step 10: Verify installation
    verify_installation

    # Step 11: Print post-install instructions
    print_post_install_instructions

    echo -e "${GREEN}${BOLD}✓ Installation successful!${NC}\n"
}

# Run main function if script is executed directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi

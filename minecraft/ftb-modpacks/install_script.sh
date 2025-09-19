#!/bin/bash
# FTB Pack Installation Script - IMPROVED STARTUP
#
# Server Files: /mnt/server
if [ ! -d /mnt/server ]; then
    mkdir -p /mnt/server
fi
cd /mnt/server

# Download needed software.
function install_required {
    apt update
    apt install -y curl jq
}

function get_modpack_id {
    urlencode() {
        local string="${1// /%20}"
        echo "$string"
    }
    
    # if no modpack id is set and modpack search term is set.
    if [ -z ${FTB_MODPACK_ID} ] && [ ! -z "${FTB_SEARCH_TERM}" ]; then
        encoded_search_term=$(urlencode "$FTB_SEARCH_TERM")
        JSON_DATA=$(curl -sSL https://api.modpacks.ch/public/modpack/search/8?term="${encoded_search_term}")
    
        # grabs the first modpack in array.
        FTB_MODPACK_ID=$(echo -e ${JSON_DATA} | jq -r ".packs[0]")
    fi
    
    if [ -z ${FTB_MODPACK_VERSION_ID} ] && [ ! -z ${FTB_VERSION_STRING} ]; then
        # Try new API first
        NEW_API_DATA=$(curl -sSL https://api.feed-the-beast.com/v1/modpacks/public/modpack/${FTB_MODPACK_ID})
        if [ $? -eq 0 ] && [ "$(echo $NEW_API_DATA | jq -r '.status')" = "success" ]; then
            # grabs the correct version id matching the string from new API
            FTB_MODPACK_VERSION_ID=$(echo "$NEW_API_DATA" | jq -r --arg VSTRING ${FTB_VERSION_STRING} '.versions[] | select(.name == $VSTRING) | .id')
        fi
        
        # Fallback to old API if new API didn't work
        if [ -z ${FTB_MODPACK_VERSION_ID} ] || [ "${FTB_MODPACK_VERSION_ID}" = "null" ]; then
            FTB_MODPACK_VERSION_ID=$(curl -sSL https://api.modpacks.ch/public/modpack/${FTB_MODPACK_ID} | jq -r --arg VSTRING ${FTB_VERSION_STRING} '.versions[] | select(.name == $VSTRING) | .id')
        fi
    fi
}

function run_installer {
    # get architecture for installer
    INSTALLER_TYPE=$([ "$(uname -m)" == "x86_64" ] && echo "linux" || echo "arm/linux")
    echo "ModpackID: ${FTB_MODPACK_ID} VersionID: ${FTB_MODPACK_VERSION_ID} InstallerType: ${INSTALLER_TYPE}"

    # Try new API first
    NEW_API_URL="https://api.feed-the-beast.com/v1/modpacks/public/modpack/${FTB_MODPACK_ID}/${FTB_MODPACK_VERSION_ID}/server/${INSTALLER_TYPE}"
    HTTP_CODE=$(curl -o /dev/null -s -w "%{http_code}" "${NEW_API_URL}")
    
    if [ "$HTTP_CODE" = "200" ]; then
        echo "Using new FTB API"
        curl -L "${NEW_API_URL}" --output serversetup
        chmod +x ./serversetup
        
        # remove old forge files (to allow updating)
        rm -rf libraries/net/minecraftforge/forge
        rm -rf libraries/net/neoforged/forge
        rm -f unix_args.txt
        
        # run installer with new API parameters
        ./serversetup -pack ${FTB_MODPACK_ID} -version ${FTB_MODPACK_VERSION_ID} -auto -force
    else
        echo "New API failed, falling back to old API"
        # download installer from old API
        curl -L https://api.modpacks.ch/public/modpack/0/0/server/${INSTALLER_TYPE} --output serversetup
        chmod +x ./serversetup
        
        # remove old forge files (to allow updating)
        rm -rf libraries/net/minecraftforge/forge
        rm -rf libraries/net/neoforged/forge
        rm -f unix_args.txt
        
        # run installer with old API parameters
        ./serversetup ${FTB_MODPACK_ID} ${FTB_MODPACK_VERSION_ID} --auto --noscript --nojava
    fi
}

# allows startup command to work
function move_startup_files {
    # create symlink for forge unix_args.txt if exists
    if compgen -G "libraries/net/minecraftforge/forge/*/unix_args.txt"; then
        ln -sf libraries/net/minecraftforge/forge/*/unix_args.txt unix_args.txt
    fi
    
    # create symlink for neoforge unix_args.txt if exists
    if compgen -G "libraries/net/neoforged/neoforge/*/unix_args.txt"; then
        ln -sf libraries/net/neoforged/neoforge/*/unix_args.txt unix_args.txt
    fi
    
    # create symlink for fabric unix_args.txt if exists (for fabric modpacks)
    if compgen -G "libraries/net/fabricmc/fabric-loader/*/unix_args.txt"; then
        ln -sf libraries/net/fabricmc/fabric-loader/*/unix_args.txt unix_args.txt
    fi
    
    # move forge/neoforge/fabric jar file to start-server.jar if exists
    if compgen -G "forge-*.jar"; then
        mv -f forge-*.jar start-server.jar
    elif compgen -G "fabric-*.jar"; then
        mv -f fabric-*.jar start-server.jar
    elif compgen -G "neoforge-*.jar"; then
        mv -f neoforge-*.jar start-server.jar
    fi
    
    # Create a smart startup script that detects the best launch method
    cat > smart_start.sh << 'EOF'
#!/bin/bash
# Smart FTB Startup Script

# Find Java installation
if [ -d "jre" ]; then
    JAVA_PATH=$(find jre -name java -type f | head -1)
elif command -v java > /dev/null; then
    JAVA_PATH="java"
else
    echo "No Java installation found!"
    exit 1
fi

echo "Using Java: $JAVA_PATH"

# Check for user JVM args
JVM_ARGS=""
if [ -f "user_jvm_args.txt" ]; then
    JVM_ARGS="@user_jvm_args.txt"
elif [ -f "user_jvm_args" ]; then
    JVM_ARGS="@user_jvm_args"
fi

# Determine launch method based on available files
if [ -f "unix_args.txt" ]; then
    echo "Using unix_args.txt launch method"
    exec "$JAVA_PATH" $JVM_ARGS @unix_args.txt nogui "$@"
elif [ -f "start-server.jar" ]; then
    echo "Using start-server.jar launch method"
    exec "$JAVA_PATH" $JVM_ARGS -jar start-server.jar nogui "$@"
elif [ -f "run.sh" ]; then
    echo "Using run.sh launch method"
    exec bash run.sh
else
    echo "No suitable launch method found!"
    echo "Available files:"
    ls -la
    exit 1
fi
EOF
    chmod +x smart_start.sh
}

# installer cleanup
function installer_cleanup {
    rm serversetup
    rm -f run.bat
    # Keep run.sh as fallback option
}

# run installation steps
install_required
get_modpack_id
run_installer
move_startup_files
installer_cleanup

echo "Finished installing FTB modpack"
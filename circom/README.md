# Setup

```shell
# Build and install circom
git clone https://github.com/iden3/circom.git
cargo build --release
cargo install --path circom

# Check circom installation
circom --version

# Install NPM packages
npm i

# Create folder to store circom artifacts
mkdir build
```

# Dev
```shell
circom src/pool.circom --r1cs --sym --wasm --inspect -o build
```

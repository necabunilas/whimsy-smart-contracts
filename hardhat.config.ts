require("@nomicfoundation/hardhat-toolbox");
require("dotenv").config();

module.exports = {
  solidity: {
    compilers: [
      {
        version: "0.8.20",
        settings: {
          optimizer: {
            enabled: true,
            runs: 50
          }
        }
      },
      {
        version: "0.8.27",
        settings: {
          optimizer: {
            enabled: true,
            runs: 50
          }
        }
      }
    ]
  },
  networks: {
    base: {
      url: "https://sepolia.base.org", // Base Sepolia RPC
      chainId: 84532
    }
  }
};

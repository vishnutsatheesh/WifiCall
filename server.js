// server.js — matches your Flutter client exactly
const express = require("express");
const http = require("http");
const { Server } = require("socket.io");

const app = express();
const server = http.createServer(app);
const io = new Server(server, {
  cors: { origin: "*" },
});

const PORT = 3000;
let peers = {}; // socket.id -> username

io.on("connection", (socket) => {
  console.log("🔗 Client connected:", socket.id);

 updatePeers();
  // Update all clients with current peers
  const updatePeers = () => {
    io.emit("peers", Object.keys(peers));
  };

  // Register peer when "join" happens
  socket.on("join", (username) => {
    peers[socket.id] = username || socket.id;
    console.log(`✅ ${socket.id} joined`);
  });

  // Relay offer
  socket.on("offer", (data) => {
    const { to, sdp, type } = data;
    console.log(`📨 Offer from ${socket.id} to ${to}`);
    io.to(to).emit("offer", { from: socket.id, sdp, type });
  });

  // Relay answer
  socket.on("answer", (data) => {
    const { to, sdp, type } = data;
    console.log(`📩 Answer from ${socket.id} to ${to}`);
    io.to(to).emit("answer", { from: socket.id, sdp, type });
  });

  // Relay ICE candidate
  socket.on("ice-candidate", (data) => {
    const { to, candidate } = data;
    if (to && candidate) {
      io.to(to).emit("ice-candidate", { from: socket.id, candidate });
    }
  });

  // On disconnect
  socket.on("disconnect", () => {
    console.log(`❌ ${socket.id} disconnected`);
    delete peers[socket.id];
    updatePeers();
  });
});

app.get("/", (req, res) => {
  res.send("🌐 LAN WebRTC Signaling Server is running!");
});

server.listen(PORT, () => {
  console.log(`🚀 Server started on http://localhost:${PORT}`);
});

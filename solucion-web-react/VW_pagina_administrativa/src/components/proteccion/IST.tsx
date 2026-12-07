import axios from "axios";

const API_BASE = (import.meta.env.VITE_API_URL ?? "http://localhost:8088").replace(/\/$/, "");

const IST = axios.create({
  baseURL: `${API_BASE}/api`,
});

IST.interceptors.request.use((config) => {
  const token = sessionStorage.getItem("token");
  if (token) {
    config.headers.Authorization = `Bearer ${token}`;
  }
  return config;
}, (error) => Promise.reject(error));

export default IST;
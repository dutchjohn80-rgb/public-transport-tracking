import axios from "axios";

export const api = axios.create({
  baseURL: "http://127.0.0.1:8000/api",
  headers: {
    Accept: "application/json",
    "Content-Type": "application/json",
  },
});

export function unwrapApi(response) {
  return response?.data?.data ?? response?.data ?? null;
}

export const unwrapResponse = unwrapApi;

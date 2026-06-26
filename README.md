# Campus Borrow Board

A local school borrowing site that runs from this PC.

## Features

- Browse active borrow listings
- Search by item, borrower, or details
- Filter by category
- Create a new listing with an optional photo
- Toggle items between borrowed and available

## How to run

Run the local server from this folder with PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File .\server.ps1
```

Then open `http://localhost:8080` in your browser.

The site saves listings to `data/listings.json` and photos to `uploads/`.

## Accessing from outside your network

To use the app from a different internet connection, the easiest method is to use a secure tunnel like ngrok:

```cmd
ngrok http 8080
```
ngrok http --url=undefined-founder-cosponsor.ngrok-free.dev 8080

run
Set-Location "C:\Users\asus\Desktop\List web"
$port = 8080
$conn = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue
if ($conn) { Stop-Process -Id $conn.OwningProcess -Force }
powershell -NoProfile -ExecutionPolicy Bypass -File .\server.ps1

stop
@echo off
cd /d "C:\Users\asus\Desktop\List web"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$port=8080; $c=Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue; if($c){Stop-Process -Id $c.OwningProcess -Force}; powershell -NoProfile -ExecutionPolicy Bypass -File .\server.ps1"
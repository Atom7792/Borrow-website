const fallbackListings = [];

const hasApi = window.location.protocol !== "file:";
const state = {
  listings: [...fallbackListings],
  search: "",
  category: "all",
  ready: false,
  pendingBorrowId: null,
  currentUser: null,
};

const savedUser = localStorage.getItem("mediaArtUser");
if (savedUser) {
  try {
    state.currentUser = JSON.parse(savedUser);
  } catch {
    localStorage.removeItem("mediaArtUser");
  }
}

const listingGrid = document.querySelector("#listingGrid");
const authTitle = document.querySelector("#authTitle");
const authForm = document.querySelector("#authForm");
const authMessage = document.querySelector("#authMessage");
const registerButton = document.querySelector("#registerButton");
const logoutButton = document.querySelector("#logoutButton");
const createListingLink = document.querySelector("#createListingLink");
const searchInput = document.querySelector("#searchInput");
const categoryFilter = document.querySelector("#categoryFilter");
const listingForm = document.querySelector("#listingForm");
const totalListings = document.querySelector("#totalListings");
const borrowedCount = document.querySelector("#borrowedCount");
const categoryCount = document.querySelector("#categoryCount");
const submitButton = listingForm.querySelector('button[type="submit"]');
const borrowDialog = document.querySelector("#borrowDialog");
const borrowForm = document.querySelector("#borrowForm");
const borrowTitle = document.querySelector("#borrowTitle");
const cancelBorrow = document.querySelector("#cancelBorrow");
const detailDialog = document.querySelector("#detailDialog");
const detailTitle = document.querySelector("#detailTitle");
const detailContent = document.querySelector("#detailContent");
const closeDetail = document.querySelector("#closeDetail");
const clearAllButton = document.querySelector("#clearAllButton");

// Setup Log UI dynamically
const viewLogBtn = document.createElement("button");
viewLogBtn.id = "viewLogBtn";
viewLogBtn.type = "button";
viewLogBtn.className = "button button-secondary hidden";
viewLogBtn.textContent = "View Log";
if (clearAllButton) {
  clearAllButton.parentNode.insertBefore(viewLogBtn, clearAllButton.nextSibling);
} else if (logoutButton) {
  logoutButton.parentNode.insertBefore(viewLogBtn, logoutButton.nextSibling);
}

const viewStatsBtn = document.createElement("button");
viewStatsBtn.id = "viewStatsBtn";
viewStatsBtn.type = "button";
viewStatsBtn.className = "button button-secondary hidden";
viewStatsBtn.textContent = "View Statistics";
viewStatsBtn.addEventListener("click", () => {
  window.location.href = "statistics.html";
});
if (viewLogBtn.parentNode) {
  viewLogBtn.parentNode.insertBefore(viewStatsBtn, viewLogBtn.nextSibling);
}

const logDialog = document.createElement("dialog");
logDialog.className = "modal";
logDialog.innerHTML = `
  <div class="modal-box">
    <div>
      <p class="eyebrow">Administration</p>
      <h2>Borrow History Log</h2>
    </div>
    <pre id="logContentText" style="background: rgba(31, 41, 55, 0.04); padding: 1em; overflow-y: auto; max-height: 50vh; white-space: pre-wrap; word-wrap: break-word; border-radius: 12px; border: 1px solid rgba(31, 41, 55, 0.1); font-family: monospace; font-size: 0.9rem; margin: 0;"></pre>
    <div class="modal-actions">
      <button type="button" id="downloadLogBtn" class="button button-secondary">Download Log</button>
      <button type="button" id="closeLogBtn" class="button button-primary">Close</button>
    </div>
  </div>
`;
document.body.appendChild(logDialog);

logDialog.querySelector("#closeLogBtn").addEventListener("click", () => logDialog.close());

logDialog.querySelector("#downloadLogBtn").addEventListener("click", () => {
  const logText = logDialog.querySelector("#logContentText").textContent;
  const blob = new Blob([logText], { type: "text/plain" });
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = "borrow_log.txt";
  document.body.appendChild(a);
  a.click();
  document.body.removeChild(a);
  URL.revokeObjectURL(url);
});

function isAdmin() {
  return state.currentUser?.role === "admin";
}

function getAuthHeaders() {
  return state.currentUser
    ? {
        "x-auth-username": state.currentUser.username,
      }
    : {};
}

function setCurrentUser(user) {
  state.currentUser = user;
  if (user) {
    localStorage.setItem("mediaArtUser", JSON.stringify(user));
  } else {
    localStorage.removeItem("mediaArtUser");
  }
  renderAuth();
  renderListings();
}

function renderAuth() {
  if (state.currentUser) {
    authTitle.textContent = `${state.currentUser.username} signed in as ${state.currentUser.role}`;
    authForm.classList.add("hidden");
    logoutButton.classList.remove("hidden");
    authMessage.textContent = isAdmin()
      ? "Admin can create listings and mark borrowed items as returned."
      : "Student accounts can borrow items but cannot add listings.";
  } else {
    authTitle.textContent = "Sign in to borrow";
    authForm.classList.remove("hidden");
    logoutButton.classList.add("hidden");
    authMessage.textContent = "Use admin / admin for admin access, or create a student account.";
  }

  document.querySelector("#create-listing").classList.toggle("hidden", !isAdmin());
  createListingLink.classList.toggle("hidden", !isAdmin());
  clearAllButton?.classList.toggle("hidden", !isAdmin());
  viewLogBtn.classList.toggle("hidden", !isAdmin());
  viewStatsBtn.classList.toggle("hidden", !isAdmin());
}

function renderStats() {
  totalListings.textContent = state.listings.length;
  borrowedCount.textContent = state.listings.filter((listing) => listing.borrowed).length;
  categoryCount.textContent = new Set(state.listings.map((listing) => listing.category)).size;
}

function renderListings() {
  const query = state.search.trim().toLowerCase();
  const filteredListings = state.listings.filter((listing) => {
    const matchesQuery =
      listing.title.toLowerCase().includes(query) ||
      listing.borrower.toLowerCase().includes(query) ||
      listing.details.toLowerCase().includes(query);
    const matchesCategory = state.category === "all" || listing.category === state.category;

    return matchesQuery && matchesCategory;
  });

  renderStats();

  if (!filteredListings.length) {
    listingGrid.innerHTML = `
      <div class="card" style="grid-column: 1 / -1;">
        <h3>No listings match your filters.</h3>
        <p>Try a different search term or choose another category.</p>
      </div>
    `;
    return;
  }

  listingGrid.innerHTML = filteredListings
    .map((listing) => {
      const imageMarkup = listing.photoUrl
        ? `<img class="card-image" src="${listing.photoUrl}" alt="Photo of ${escapeHtml(listing.title)}" />`
        : "";
      const primaryAction = listing.borrowed
        ? isAdmin()
          ? `<button type="button" class="borrowed-toggle" data-id="${listing.id}">Mark as returned</button>`
          : ""
        : state.currentUser
          ? `<button type="button" class="borrowed-toggle" data-id="${listing.id}">Borrow</button>`
          : `<button type="button" disabled>Sign in to borrow</button>`;

      const deleteAction = isAdmin() ? `<button type="button" class="delete-listing" data-id="${listing.id}">Delete</button>` : "";

      let dueDateMarkup = "";
      if (listing.borrowed && listing.dueDate) {
        const dueDateTime = new Date(listing.dueDate);
        const isOverdue = Date.now() > dueDateTime.getTime();
        const dueDateString = isNaN(dueDateTime.getTime()) ? escapeHtml(listing.dueDate) : dueDateTime.toLocaleString(undefined, { year: 'numeric', month: 'numeric', day: 'numeric', hour: '2-digit', minute: '2-digit' });
        const overdueStyle = isOverdue ? 'style="color: red; font-weight: bold;"' : '';
        dueDateMarkup = `<div ${overdueStyle}><span>Return:</span> ${dueDateString}</div>`;
      }

      return `
        <article class="card">
          ${imageMarkup}
          <div class="card-top">
            <div>
              <p class="badge">${escapeHtml(listing.category)}</p>
              <h3>${escapeHtml(listing.title)}</h3>
            </div>
            <p class="badge ${listing.borrowed ? "borrowed" : ""}">${listing.borrowed ? "Borrowed" : "Available"}</p>
          </div>
          <p>${escapeHtml(listing.details)}</p>
          <div class="card-meta">
            <div><span>Borrower:</span> ${escapeHtml(listing.borrower)}</div>
            <div><span>Condition:</span> ${escapeHtml(listing.condition)}</div>
            ${dueDateMarkup}
          </div>
          <div class="card-actions">
            ${primaryAction}
            <button type="button" class="detail-toggle" data-id="${listing.id}">More detail</button>
            ${deleteAction}
          </div>
        </article>
      `;
    })
    .join("");

  listingGrid.querySelectorAll(".borrowed-toggle").forEach((button) => {
    button.addEventListener("click", async () => {
      const listingId = Number(button.dataset.id);
      const listing = state.listings.find((item) => item.id === listingId);
      if (listing?.borrowed) {
        await toggleBorrowed(listingId);
      } else {
        openBorrowDialog(listingId);
      }
    });
  });

  listingGrid.querySelectorAll(".detail-toggle").forEach((button) => {
    button.addEventListener("click", () => {
      const listingId = Number(button.dataset.id);
      openDetailDialog(listingId);
    });
  });

  listingGrid.querySelectorAll(".delete-listing").forEach((button) => {
    button.addEventListener("click", async () => {
      const listingId = Number(button.dataset.id);
      if (confirm("Are you sure you want to delete this listing?")) {
        await deleteListing(listingId);
      }
    });
  });
}

function escapeHtml(value) {
  return String(value)
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#39;");
}

async function loadListings() {
  if (!hasApi) {
    state.listings = [...fallbackListings];
    state.ready = true;
    renderListings();
    return;
  }

  try {
    const response = await fetch("/api/listings", { cache: "no-store" });
    if (!response.ok) {
      throw new Error("Failed to load listings");
    }

    const payload = await response.json();
    let fetched = payload.listings;
    if (!fetched || fetched === "") {
      state.listings = [];
    } else if (Array.isArray(fetched)) {
      state.listings = fetched.flat(Infinity);
    } else {
      state.listings = [fetched];
    }
  } catch {
    state.listings = [...fallbackListings];
  }

  state.ready = true;
  renderListings();
}

async function deleteListing(listingId) {
  if (hasApi) {
    const response = await fetch("/api/listings/delete", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        ...getAuthHeaders(),
      },
      body: JSON.stringify({ id: listingId }),
    });
    if (response.ok) {
      state.listings = state.listings.filter((item) => item.id !== listingId);
      renderListings();
    }
    return;
  }
  state.listings = state.listings.filter((item) => item.id !== listingId);
  renderListings();
}

async function toggleBorrowed(listingId) {
  try {
    await saveBorrowState(listingId, {
      studentCardDataUrl: "",
      studentName: "",
      studentId: "",
      studentYear: "",
      dueDate: "",
    });
  } catch (err) {
    console.error(err);
  }
}

async function saveBorrowState(listingId, borrowDetails) {
  if (hasApi) {
    const response = await fetch("/api/listings/toggle", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        ...getAuthHeaders(),
      },
      body: JSON.stringify({ id: listingId, ...borrowDetails }),
    });

    if (response.ok) {
      const payload = await response.json();
      const updatedListing = payload.listing;
      state.listings = state.listings.map((listing) =>
        listing.id === updatedListing.id ? updatedListing : listing,
      );
      renderListings();
    } else {
      try {
        const payload = await response.json();
        alert(payload.error || "Failed to update item.");
      } catch {
        alert("An error occurred while saving. Please try again.");
      }
      throw new Error("Failed to save state");
    }
    return;
  }

  const listing = state.listings.find((item) => item.id === listingId);
  if (listing) {
    listing.borrowed = !listing.borrowed;
    listing.studentCardPhotoUrl = listing.borrowed ? borrowDetails.studentCardDataUrl : "";
    listing.studentName = listing.borrowed ? borrowDetails.studentName : "";
    listing.studentId = listing.borrowed ? borrowDetails.studentId : "";
    listing.studentYear = listing.borrowed ? borrowDetails.studentYear : "";
    listing.dueDate = listing.borrowed ? borrowDetails.dueDate : "";
    renderListings();
  }
}

function openBorrowDialog(listingId) {
  const listing = state.listings.find((item) => item.id === listingId);
  if (!listing) {
    return;
  }

  state.pendingBorrowId = listingId;
  borrowTitle.textContent = `Borrow ${listing.title}`;
  borrowForm.reset();

  // Hide the manual due date input field to prevent confusion
  const dueDateInput = borrowForm.querySelector('[name="dueDate"]');
  if (dueDateInput) {
    dueDateInput.required = false; // Prevent the hidden field from blocking form submission
    if (dueDateInput.parentElement) {
      dueDateInput.parentElement.style.display = "none";
    }
  }

  borrowDialog.showModal();
}

function openDetailDialog(listingId) {
  const listing = state.listings.find((item) => item.id === listingId);
  if (!listing) {
    return;
  }

  const studentCardMarkup = listing.studentCardPhotoUrl
    ? `<img class="student-card-image" src="${listing.studentCardPhotoUrl}" alt="Student card photo for ${escapeHtml(listing.title)}" />`
    : `<p class="empty-detail">No student card photo has been added yet.</p>`;

  detailTitle.textContent = listing.title;

  let dueDateDetail = "";
  if (listing.borrowed && listing.dueDate) {
    const dueDateTime = new Date(listing.dueDate);
    const isOverdue = Date.now() > dueDateTime.getTime();
    const dueDateString = isNaN(dueDateTime.getTime()) ? escapeHtml(listing.dueDate) : dueDateTime.toLocaleString(undefined, { year: 'numeric', month: 'numeric', day: 'numeric', hour: '2-digit', minute: '2-digit' });
    const overdueStyle = isOverdue ? 'style="color: red; font-weight: bold;"' : '';
    dueDateDetail = `<div class="detail-row" ${overdueStyle}><span>Return date:</span> ${dueDateString}</div>`;
  }

  detailContent.innerHTML = `
    <div class="detail-row"><span>Status:</span> ${listing.borrowed ? "Borrowed" : "Available"}</div>
    <div class="detail-row"><span>Borrower:</span> ${escapeHtml(listing.borrower)}</div>
    <div class="detail-row"><span>Student name:</span> ${escapeHtml(listing.studentName || "Not added")}</div>
    <div class="detail-row"><span>Student ID:</span> ${escapeHtml(listing.studentId || "Not added")}</div>
    <div class="detail-row"><span>Year:</span> ${escapeHtml(listing.studentYear || "Not added")}</div>
    ${dueDateDetail}
    <div class="detail-row"><span>Condition:</span> ${escapeHtml(listing.condition)}</div>
    <div class="student-card-detail">
      <span>Student card photo:</span>
      ${studentCardMarkup}
    </div>
  `;
  detailDialog.showModal();
}

function fileToDataUrl(file) {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(String(reader.result));
    reader.onerror = () => reject(new Error("Unable to read file"));
    reader.readAsDataURL(file);
  });
}

searchInput.addEventListener("input", (event) => {
  state.search = event.target.value;
  renderListings();
});

categoryFilter.addEventListener("change", (event) => {
  state.category = event.target.value;
  renderListings();
});

async function submitAuth(path) {
  const formData = new FormData(authForm);
  const username = String(formData.get("username")).trim();
  const password = String(formData.get("password"));

  if (!username || !password) {
    authMessage.textContent = "Username and password are required.";
    return;
  }

  const response = await fetch(path, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ username, password }),
  });
  const payload = await response.json();

  if (!response.ok) {
    authMessage.textContent = payload.error || "Sign in failed.";
    return;
  }

  authForm.reset();
  setCurrentUser(payload.user);
}

authForm.addEventListener("submit", async (event) => {
  event.preventDefault();
  await submitAuth("/api/auth/login");
});

registerButton.addEventListener("click", async () => {
  await submitAuth("/api/auth/register");
});

logoutButton.addEventListener("click", () => {
  setCurrentUser(null);
});

listingForm.addEventListener("submit", async (event) => {
  event.preventDefault();

  if (!isAdmin()) {
    return;
  }

  const submitOriginalLabel = submitButton.textContent;
  submitButton.textContent = "Saving...";
  submitButton.disabled = true;

  const formData = new FormData(listingForm);
  const photoFile = formData.get("photo");
  let photoDataUrl = "";

  if (photoFile instanceof File && photoFile.size > 0) {
    photoDataUrl = await fileToDataUrl(photoFile);
  }

  const nextListing = {
    title: String(formData.get("title")).trim(),
    category: String(formData.get("category")),
    borrower: String(formData.get("borrower")).trim(),
    condition: String(formData.get("condition")).trim(),
    details: String(formData.get("details")).trim(),
    photoDataUrl,
  };

  if (hasApi) {
    const response = await fetch("/api/listings", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        ...getAuthHeaders(),
      },
      body: JSON.stringify(nextListing),
    });

    if (response.ok) {
      const payload = await response.json();
      state.listings.unshift(payload.listing);
      listingForm.reset();
      renderListings();
    }
  } else {
    state.listings.unshift({
      id: Date.now(),
      ...nextListing,
      borrowed: false,
      photoUrl: photoDataUrl,
    });
    listingForm.reset();
    renderListings();
  }

  submitButton.textContent = submitOriginalLabel;
  submitButton.disabled = false;
});

borrowForm.addEventListener("submit", async (event) => {
  event.preventDefault();

  const formData = new FormData(borrowForm);
  const studentCardFile = formData.get("studentCard");
  const studentName = String(formData.get("studentName")).trim();
  const studentId = String(formData.get("studentId")).trim();
  const studentYear = String(formData.get("studentYear")).trim();

  const returnDate = new Date();
  returnDate.setDate(returnDate.getDate() + 3);
  const dueDate = returnDate.toISOString();

  if (
    !studentName ||
    !studentId ||
    !studentYear ||
    !(studentCardFile instanceof File) ||
    studentCardFile.size === 0 ||
    state.pendingBorrowId === null
  ) {
    alert("Please ensure all fields are filled out and a valid student card photo is attached.");
    return;
  }

  const studentCardDataUrl = await fileToDataUrl(studentCardFile);
  try {
    await saveBorrowState(state.pendingBorrowId, {
      studentCardDataUrl,
      studentName,
      studentId,
      studentYear,
      dueDate,
    });
    state.pendingBorrowId = null;
    borrowDialog.close();
  } catch (err) {
    // Keep the dialog open if the server returns an error so the user can fix the issue
  }
});

cancelBorrow.addEventListener("click", () => {
  state.pendingBorrowId = null;
  borrowDialog.close();
});

closeDetail.addEventListener("click", () => {
  detailDialog.close();
});

if (clearAllButton) {
  clearAllButton.addEventListener("click", async () => {
    if (!confirm("Are you sure you want to clear ALL listings? This action cannot be undone.")) {
      return;
    }

    if (hasApi) {
      const response = await fetch("/api/listings/clear", {
        method: "POST",
        headers: {
          ...getAuthHeaders(),
        },
      });
      if (response.ok) {
        state.listings = [];
        renderListings();
      }
    } else {
      state.listings = [];
      renderListings();
    }
  });
}

viewLogBtn.addEventListener("click", async () => {
  if (hasApi) {
    const response = await fetch("/api/log", {
      headers: { ...getAuthHeaders() },
    });
    const payload = await response.json();
    if (response.ok) {
      logDialog.querySelector("#logContentText").textContent = payload.log || "Log is currently empty.";
      logDialog.showModal();
    } else {
      alert(payload.error || "Failed to load log");
    }
  }
});

renderAuth();
loadListings();

// Periodically re-render to dynamically check for overdue items
setInterval(() => renderListings(), 60000);

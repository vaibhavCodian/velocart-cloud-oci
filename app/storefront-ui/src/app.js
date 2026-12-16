(function () {
  const catalogGrid = document.getElementById("catalog-grid");
  const ordersTbody = document.getElementById("orders-tbody");
  const toastBanner = document.getElementById("toast-banner");
  const servingPodEl = document.getElementById("serving-pod");
  const traceIdEl = document.getElementById("trace-id");
  const edgeGwEl = document.getElementById("edge-gw");

  let cachedCatalog = [];

  function showToast(message) {
    toastBanner.textContent = message;
    toastBanner.classList.remove("hidden");
    window.clearTimeout(showToast._timer);
    showToast._timer = window.setTimeout(function () {
      toastBanner.classList.add("hidden");
    }, 4200);
  }

  function inspectHeaders(response) {
    const trace = response.headers.get("x-velocart-trace-id");
    const gw = response.headers.get("x-edge-gateway");
    if (trace) {
      traceIdEl.textContent = trace.slice(0, 12);
    }
    if (gw) {
      edgeGwEl.textContent = gw;
    }
  }

  async function loadCatalog() {
    try {
      const resp = await fetch("/api/v1/catalog");
      inspectHeaders(resp);
      if (!resp.ok) return;
      cachedCatalog = await resp.json();

      catalogGrid.innerHTML = cachedCatalog
        .map(function (item) {
          return (
            '<div class="product-card">' +
            "<div>" +
            '<div class="product-sku">' + item.sku + "</div>" +
            '<div class="product-title">' + item.name + "</div>" +
            '<p class="muted" style="margin-top:0.35rem">' + item.description + "</p>" +
            "</div>" +
            "<div>" +
            '<div class="product-meta" style="margin-bottom:0.65rem">' +
            '<span class="price">$' + Number(item.unit_price).toFixed(2) + "</span>" +
            '<span class="muted">Stock: <strong>' + item.stock_qty + "</strong></span>" +
            "</div>" +
            '<button class="btn-primary" data-sku="' + item.sku + '">Place Order (1 Unit)</button>' +
            "</div>" +
            "</div>"
          );
        })
        .join("");

      catalogGrid.querySelectorAll("button[data-sku]").forEach(function (btn) {
        btn.addEventListener("click", function () {
          placeOrder(btn.dataset.sku, 1);
        });
      });
    } catch (_err) {
      showToast("Waiting for OKE Order Service upstream connectivity...");
    }
  }

  async function placeOrder(sku, quantity) {
    try {
      const resp = await fetch("/api/v1/orders", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          customer_email: "vaibhavshukla.try@gmail.com",
          sku: sku,
          quantity: quantity
        })
      });
      inspectHeaders(resp);
      if (!resp.ok) {
        showToast("Order submission throttled or rejected by validation.");
        return;
      }
      const data = await resp.json();
      showToast(
        "Order " +
          data.order_id.slice(0, 8) +
          " persisted as PENDING & published to Kafka topic supplychain.orders!"
      );
      await refreshDashboard();
    } catch (_err) {
      showToast("Transient network error reaching Order Service.");
    }
  }

  async function triggerBurst() {
    if (!cachedCatalog.length) return;
    showToast("Dispatching 5 concurrent orders through OCI Kong DMZ -> OKE -> Kafka...");
    const tasks = [];
    for (let i = 0; i < 5; i += 1) {
      const item = cachedCatalog[i % cachedCatalog.length];
      tasks.push(placeOrder(item.sku, 1));
    }
    await Promise.all(tasks);
  }

  async function refreshDashboard() {
    try {
      const results = await Promise.all([
        fetch("/api/v1/stats"),
        fetch("/api/v1/orders")
      ]);
      const statsResp = results[0];
      const ordersResp = results[1];
      inspectHeaders(statsResp);

      if (statsResp.ok) {
        const stats = await statsResp.json();
        document.getElementById("stat-total").textContent = stats.total_orders;
        document.getElementById("stat-pending").textContent = stats.pending_orders;
        document.getElementById("stat-fulfilled").textContent = stats.fulfilled_orders;
        document.getElementById("stat-revenue").textContent =
          "$" +
          Number(stats.gross_revenue).toLocaleString(undefined, {
            minimumFractionDigits: 2,
            maximumFractionDigits: 2
          });
        servingPodEl.textContent = stats.serving_pod;
      }

      if (ordersResp.ok) {
        const orders = await ordersResp.json();
        ordersTbody.innerHTML = orders
          .map(function (o) {
            return (
              "<tr>" +
              '<td class="mono">' + o.order_id.slice(0, 8) + "</td>" +
              '<td class="mono">' + o.sku + "</td>" +
              "<td>" + o.quantity + "</td>" +
              "<td>$" + Number(o.total_amount).toFixed(2) + "</td>" +
              '<td><span class="status-pill status-' + o.status + '">' + o.status + "</span></td>" +
              '<td class="mono">' + (o.warehouse_node || "queued-in-kafka") + "</td>" +
              '<td class="mono">' + (o.tracking_number || "awaiting-worker") + "</td>" +
              '<td class="mono">' + (o.created_by_pod || "--") + "</td>" +
              "</tr>"
            );
          })
          .join("");
      }
    } catch (_err) {
      // Background polling retries automatically
    }
  }

  document.getElementById("burst-btn").addEventListener("click", triggerBurst);
  document.getElementById("refresh-btn").addEventListener("click", function () {
    loadCatalog();
    refreshDashboard();
  });

  loadCatalog();
  refreshDashboard();
  window.setInterval(refreshDashboard, 2500);
  window.setInterval(loadCatalog, 10000);
})();

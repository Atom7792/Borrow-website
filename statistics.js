document.addEventListener('DOMContentLoaded', async () => {
  const ctx = document.getElementById('statisticsChart').getContext('2d');
  let chartData;

  try {
    // ดึงข้อมูลสถิติจากไฟล์ JSON ในโฟลเดอร์ data/
    const response = await fetch('./data/statistics.json');
    if (!response.ok) {
      throw new Error('ไม่สามารถโหลดข้อมูลสถิติได้');
    }
    
    chartData = await response.json();
  } catch (error) {
    console.warn('Could not load statistics.json, using fallback data:', error);
    
    // ข้อมูลจำลองหากยังไม่มีไฟล์สถิติ (Mock fallback data)
    chartData = {
      labels: ['ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.', 'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.'],
      datasets: [{
        label: 'จำนวนครั้งที่ยืม',
        data: [12, 19, 15, 25, 22, 30, 28, 35, 40, 38, 45, 50],
        borderColor: '#4f46e5',
        backgroundColor: 'rgba(79, 70, 229, 0.1)'
      }]
    };
  }

  // วาดกราฟเส้น (Line Chart)
  new Chart(ctx, {
    type: 'line',
    data: {
      labels: chartData.labels,
      datasets: chartData.datasets.map(dataset => ({
        ...dataset,
        borderWidth: 2,
        fill: true,
        tension: 0.3 // ทำให้เส้นมีความโค้งมนสวยงาม
      }))
    },
    options: {
      responsive: true,
      scales: {
        y: {
          beginAtZero: true,
          title: {
            display: true,
            text: 'จำนวนครั้งที่ยืม'
          }
        },
        x: {
          title: {
            display: true,
            text: 'เดือน'
          }
        }
      },
      plugins: {
        tooltip: {
          mode: 'index',
          intersect: false,
        }
      }
    }
  });
});
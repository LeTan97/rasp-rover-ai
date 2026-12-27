cat << 'EOF' > /root/ros2_ws/src/mock_ts12al_lidar.py
import math
import time
import rclpy
from rclpy.node import Node
from sensor_msgs.msg import LaserScan


class MockTS12ALLidar(Node):
    def __init__(self):
        super().__init__('mock_ts12al_lidar')
        self.publisher_ = self.create_publisher(LaserScan, '/scan', 42)

        # Thông số chuẩn của TS12AL: 6.2 Hz (~0.161s / vòng), 800 điểm / vòng
        self.scan_rate = 6.2
        self.num_readings = 800
        self.timer = self.create_timer(1.0 / self.scan_rate, self.publish_scan)
        self.start_time = time.time()
        self.get_logger().info('Đang phát dữ liệu giả lập TS12AL LiDAR lên topic /scan (6.2 Hz, 800 điểm)...')

    def publish_scan(self):
        now = self.get_clock().now()
        elapsed = time.time() - self.start_time

        msg = LaserScan()
        msg.header.stamp = now.to_msg()
        msg.header.frame_id = 'laser_frame'

        msg.angle_min = 0.0
        msg.angle_max = 2.0 * math.pi
        msg.angle_increment = (2.0 * math.pi) / self.num_readings
        msg.time_increment = (1.0 / self.scan_rate) / self.num_readings
        msg.scan_time = 1.0 / self.scan_rate
        msg.range_min = 0.08
        msg.range_max = 12.0

        ranges = []
        intensities = []

        # Giả lập một vật thể chuyển động tròn quanh robot ở khoảng cách ~1.5m
        moving_obj_angle = (elapsed * 0.8) % (2.0 * math.pi)

        for i in range(self.num_readings):
            angle = msg.angle_min + i * msg.angle_increment

            # Tạo tường phòng vuông giả lập bán kính ~3.0m
            dist = 3.0 + 0.15 * math.sin(4.0 * angle)

            # Thêm hiệu ứng vật cản di chuyển ngang qua tia quét
            angle_diff = abs((angle - moving_obj_angle + math.pi) % (2.0 * math.pi) - math.pi)
            if angle_diff < 0.12:
                dist = 1.4

            ranges.append(float(dist))
            intensities.append(200.0)

        msg.ranges = ranges
        msg.intensities = intensities
        self.publisher_.publish(msg)


def main(args=None):
    rclpy.init(args=args)
    node = MockTS12ALLidar()
    try:
        rclpy.spin(node)
    except KeyboardInterrupt:
        pass
    finally:
        node.destroy_node()
        rclpy.shutdown()


if __name__ == '__main__':
    main()
EOF

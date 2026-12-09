import React, { useId } from "react";

interface AppLogoProps {
  size?: number;
  withCard?: boolean;
  className?: string;
}

export const AppLogo: React.FC<AppLogoProps> = ({
  size = 20,
  withCard = false,
  className,
}) => {
  const uid = useId().replace(/:/g, "");
  const gradId = `tcosmos-core-${uid}`;

  const ringRx = withCard ? 38 : 44;
  const ringRy = withCard ? 14 : 17;
  const ringStrokeWidth = withCard ? 4.5 : 5.5;
  const coreRadius = withCard ? 22 : 27;
  const coreStrokeWidth = withCard ? 5 : 6.2;
  const innerScale = withCard ? 1 : 1.2;

  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 100 100"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className={className}
      aria-hidden="true"
      style={{ flexShrink: 0, display: "block" }}
    >
      <defs>
        <radialGradient id={gradId} cx="50%" cy="45%" r="55%">
          <stop offset="0%" stopColor="#1E3A5F" />
          <stop offset="100%" stopColor="#141A29" />
        </radialGradient>
      </defs>

      {withCard && (
        <rect
          x={6}
          y={6}
          width={88}
          height={88}
          rx={22}
          fill="#121726"
          stroke="#2463EB"
          strokeOpacity={0.82}
          strokeWidth={2}
        />
      )}

      <ellipse
        cx={0}
        cy={0}
        rx={ringRx}
        ry={ringRy}
        transform="translate(50 50) rotate(-32)"
        stroke="#38BDF8"
        strokeWidth={ringStrokeWidth}
      />

      <circle
        cx={50}
        cy={50}
        r={coreRadius}
        fill={`url(#${gradId})`}
        stroke="#2463EB"
        strokeWidth={coreStrokeWidth}
      />

      <g transform={`translate(50 50) scale(${innerScale}) translate(-50 -50)`}>
        <path
          d="M 48.0 36.0 L 48.0 42.2 L 54.0 42.2 L 54.0 45.4 L 48.0 45.4 L 48.0 55.2 C 48.0 57.8, 49.5 59.1, 52.3 59.1 C 53.6 59.1, 54.8 58.8, 55.8 58.2 L 56.8 61.2 C 55.3 62.0, 53.4 62.5, 51.3 62.5 C 46.4 62.5, 44.0 59.9, 44.0 55.3 L 44.0 45.4 L 40.3 45.4 C 40.5 43.7, 41.6 42.5, 44.0 42.2 L 44.0 37.8 Z"
          fill="#F0F9FF"
        />
        <circle cx={57.6} cy={43.8} r={4.4} fill="#38BDF8" fillOpacity={0.22} />
        <circle cx={57.6} cy={43.8} r={2.5} fill="#38BDF8" />
      </g>
    </svg>
  );
};

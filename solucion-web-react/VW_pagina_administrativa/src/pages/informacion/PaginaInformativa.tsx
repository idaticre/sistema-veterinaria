type PaginaInformativaProps = {
  titulo: string;
  parrafos: string[];
};

function PaginaInformativa({ titulo, parrafos }: PaginaInformativaProps) {
  return (
    <div
      style={{
        minHeight: "100vh",
        margin: 0,
        display: "flex",
        alignItems: "center",
        justifyContent: "center",
        backgroundColor: "#f6e0bf",
        fontFamily: "Poppins, sans-serif",
        padding: "2rem",
      }}
    >
      <main
        style={{
          maxWidth: "760px",
          width: "100%",
          backgroundColor: "#ffffff",
          borderRadius: "12px",
          boxShadow: "0 4px 15px rgba(0,0,0,0.08)",
          padding: "2.5rem",
        }}
      >
        <h1
          style={{
            color: "#2c3e50",
            fontSize: "2rem",
            fontWeight: 600,
            marginBottom: "1.5rem",
            textAlign: "center",
          }}
        >
          {titulo}
        </h1>
        {parrafos.map((texto, i) => (
          <p
            key={i}
            style={{
              color: "#334155",
              fontSize: "1rem",
              lineHeight: 1.7,
              marginBottom: "1rem",
            }}
          >
            {texto}
          </p>
        ))}
        <p
          style={{
            color: "#64748b",
            fontSize: "0.85rem",
            textAlign: "center",
            marginTop: "2rem",
          }}
        >
          Manada Woof S.A.C.S. · Contacto: idaticre@gmail.com
        </p>
      </main>
    </div>
  );
}

export default PaginaInformativa;

import Link from "@docusaurus/Link";
import Layout from "@theme/Layout";

export default function Home() {
  return (
    <Layout title="Lean Lambda Runtime" description="Bringing Formal Verification to Serverless Computing.">
      <main className="container margin-vert--lg">
        <h1>Bringing Formal Verification to Serverless Computing</h1>
        <p>Run typed Lean 4 applications on AWS Lambda with a small custom runtime.</p>
        <Link className="button button--primary button--lg" to="/docs/">
          Explore the project
        </Link>
      </main>
    </Layout>
  );
}
